/// The app in Amharic, keyed by its English.
///
/// Written for a shop counter, in the words shops use: ሽያጭ for a sale, ክምችት
/// for stock, ዱቤ for credit, ደንበኛ and አቅራቢ for who buys and who supplies.
/// Buttons and requests use the polite form (ይግቡ, ያስቀምጡ), which is
/// respectful and the same for a man or a woman.
///
/// A `{name}` in the English is filled in the same place in the Amharic;
/// test/l10n_test.dart checks every key that the code asks for is here and
/// that each keeps its placeholders.
const amharic = <String, String>{
  // ------------------------------------------------------------------ //
  // Language
  // ------------------------------------------------------------------ //
  'Language': 'ቋንቋ',
  'Choose a language': 'ቋንቋ ይምረጡ',

  // ------------------------------------------------------------------ //
  // lib/screens/sign_in_screen.dart
  // ------------------------------------------------------------------ //
  'Could not sign in. Please try again.':
      'መግባት አልተቻለም። እባክዎ እንደገና ይሞክሩ።',
  'Your shop, in your pocket.':
      'ሱቅዎ በኪስዎ።',
  'Server':
      'ሰርቨር',
  'Where Estock runs: the address its computer shows':
      'Estock የሚሰራበት፦ ኮምፒውተሩ የሚያሳየው አድራሻ',
  'Enter the server address, like 192.168.1.20:8000':
      'የሰርቨሩን አድራሻ ያስገቡ፤ ለምሳሌ 192.168.1.20:8000',
  'Email':
      'ኢሜይል',
  'Enter your email':
      'ኢሜይልዎን ያስገቡ',
  'Password':
      'የይለፍ ቃል',
  'Hide the password':
      'የይለፍ ቃሉን ይደብቁ',
  'Show the password':
      'የይለፍ ቃሉን ያሳዩ',
  'Enter your password':
      'የይለፍ ቃልዎን ያስገቡ',
  'Sign in':
      'ይግቡ',
  'Signing in needs a connection. After that you can keep working offline.':
      'ለመግባት ኢንተርኔት ያስፈልጋል። ከገቡ በኋላ ያለ ኢንተርኔትም መስራት ይችላሉ።',
  'Could not reach {server}. Check the address, that Estock is running on that computer, and that this phone is on the same Wi-Fi.':
      'ከ{server} ጋር መገናኘት አልተቻለም። አድራሻውን፣ Estock በዚያ ኮምፒውተር ላይ እየሰራ መሆኑን፣ እና ይህ ስልክ በተመሳሳይ Wi-Fi ላይ መሆኑን ያረጋግጡ።',
  'Could not reach {server}. Check the address (it usually ends in :8000), that Estock is running on that computer, and that this phone is on the same Wi-Fi.':
      'ከ{server} ጋር መገናኘት አልተቻለም። አድራሻውን (ብዙውን ጊዜ በ:8000 ያበቃል)፣ Estock በዚያ ኮምፒውተር ላይ እየሰራ መሆኑን፣ እና ይህ ስልክ በተመሳሳይ Wi-Fi ላይ መሆኑን ያረጋግጡ።',

  // ------------------------------------------------------------------ //
  // lib/screens/shell_screen.dart
  // ------------------------------------------------------------------ //
  'This account is read-only. Your data is safe — subscribe to record new transactions.':
      'ይህ መለያ ለንባብ ብቻ ነው። መረጃዎ ደህና ነው — አዲስ ግብይት ለመመዝገብ ይመዝገቡ (ይክፈሉ)።',
  'Home':
      'መነሻ',
  'Sales':
      'ሽያጭ',
  'New sale':
      'አዲስ ሽያጭ',
  'Stock':
      'ክምችት',
  'Shop':
      'ሱቅ',
  'More':
      'ተጨማሪ',

  // ------------------------------------------------------------------ //
  // lib/widgets/common.dart
  // ------------------------------------------------------------------ //
  'Back':
      'ይመለሱ',
  'item':
      'ዕቃ',
  'product':
      'ዕቃ',
  'time':
      'ጊዜ',
  'stock transfer':
      'የክምችት ዝውውር',
  'question':
      'ጥያቄ',
  'online order':
      'የኦንላይን ትዕዛዝ',
  'customer':
      'ደንበኛ',

  // ------------------------------------------------------------------ //
  // lib/widgets/offline_banner.dart
  // ------------------------------------------------------------------ //
  '{items} could not be saved. Tap to see why.':
      '{items} መመዝገብ አልቻሉም። ምክንያቱን ለማየት ይንኩ።',
  'No connection. You can keep selling — it is all sent when you are back online.':
      'ኢንተርኔት የለም። መሸጥ መቀጠል ይችላሉ — ኢንተርኔት ሲመለስ ሁሉም ይላካል።',
  'No connection. {items} saved on this phone, waiting to be sent.':
      'ኢንተርኔት የለም። {items} በዚህ ስልክ ተቀምጠዋል፤ ለመላክ እየጠበቁ ነው።',
  'Sending {items}…':
      '{items} በመላክ ላይ…',
  '{items} waiting to be sent.':
      '{items} ለመላክ እየጠበቁ ነው።',

  // ------------------------------------------------------------------ //
  // lib/models/stock.dart
  // ------------------------------------------------------------------ //
  'out of stock':
      'አልቋል',
  'very low':
      'በጣም ጥቂት ቀርቷል',
  'running low':
      'እያለቀ ነው',
  'enough':
      'በቂ',
  'on its way':
      'በመንገድ ላይ',
  'not sent yet':
      'ገና አልተላከም',
  'requested':
      'ተጠይቋል',
  'approved':
      'ተፈቅዷል',
  'received':
      'ደርሷል',
  'rejected':
      'ውድቅ ተደርጓል',
  'cancelled':
      'ተሰርዟል',
  'Product':
      'ዕቃ',

  // ------------------------------------------------------------------ //
  // lib/screens/home_screen.dart
  // ------------------------------------------------------------------ //
  'Waiting for you':
      'እርስዎን የሚጠብቁ',
  'Today\'s figures need a connection':
      'የዛሬ አሃዞች ኢንተርኔት ያስፈልጋቸዋል',
  'You can still record sales and look up stock. Figures update when you are back online.':
      'አሁንም ሽያጭ መመዝገብና ክምችት ማየት ይችላሉ። አሃዞቹ ኢንተርኔት ሲመለስ ይታደሳሉ።',
  'Money owed':
      'ያልተከፈለ ሂሳብ',
  'See all':
      'ሁሉንም ይዩ',
  'Customers owe you':
      'ደንበኞች ያለባቸው',
  'Overdue':
      'ጊዜው ያለፈ',
  'You owe suppliers':
      'ለአቅራቢዎች ያለብዎ',
  'Low stock':
      'እያለቀ ያለ ዕቃ',
  'Nothing needs restocking right now.':
      'አሁን የሚሞላ ዕቃ የለም።',
  'Good morning':
      'እንደምን አደሩ',
  'Good afternoon':
      'እንደምን ዋሉ',
  'Good evening':
      'እንደምን አመሹ',
  'sales made':
      'ሽያጮች',
  'items sold':
      'የተሸጡ ዕቃዎች',
  'profit':
      'ትርፍ',
  'SALES TODAY':
      'የዛሬ ሽያጭ',
  '1 online order needs you':
      '1 የኦንላይን ትዕዛዝ እርስዎን ይጠብቃል',
  '{count} online orders need you':
      '{count} የኦንላይን ትዕዛዞች እርስዎን ይጠብቃሉ',
  '1 customer says they have paid':
      '1 ደንበኛ እንደከፈለ ገልጿል',
  '{count} customers say they have paid':
      '{count} ደንበኞች እንደከፈሉ ገልጸዋል',
  '{questions} from customers':
      '{questions} ከደንበኞች',
  '{transfers} to answer':
      'ምላሽ የሚጠብቅ {transfers}',
  '{quantity} {unit} left':
      '{quantity} {unit} ቀርቷል',
  '{greeting}, {name}':
      '{greeting}፣ {name}',
  'Today, {date}':
      'ዛሬ፣ {date}',
  'to 1 supplier':
      'ለ1 አቅራቢ',
  'to {count} suppliers':
      'ለ{count} አቅራቢዎች',
  '1 unpaid delivery':
      '1 ያልተከፈለ ግዢ',
  '{count} unpaid deliveries':
      '{count} ያልተከፈሉ ግዢዎች',
  'from 1 customer':
      'ከ1 ደንበኛ',
  'from {count} customers':
      'ከ{count} ደንበኞች',
  '1 unpaid sale':
      '1 ያልተከፈለ ሽያጭ',
  '{count} unpaid sales':
      '{count} ያልተከፈሉ ሽያጮች',

  // ------------------------------------------------------------------ //
  // lib/screens/more_screen.dart
  // ------------------------------------------------------------------ //
  'Notifications':
      'ማሳወቂያዎች',
  'Requests, questions and low-stock warnings':
      'የቅርንጫፍ ጥያቄዎች፣ የደንበኛ ጥያቄዎች እና የክምችት ማስጠንቀቂያዎች',
  'Find a sale, its receipt or a refund':
      'ሽያጭን፣ ደረሰኙን ወይም ተመላሽን ያግኙ',
  'Customers':
      'ደንበኞች',
  'Who they are, what they bought, what they owe':
      'እነማን እንደሆኑ፣ ምን እንደገዙ፣ ምን ያህል ዕዳ እንዳለባቸው',
  'Suppliers':
      'አቅራቢዎች',
  'Who you buy from, and what you owe them':
      'ከማን እንደሚገዙ፣ እና ምን ያህል ዕዳ እንዳለብዎ',
  'Waiting to sync':
      'ለመላክ የሚጠብቁ',
  'Everything is synced':
      'ሁሉም ተልኳል',
  'Update offline catalogue':
      'የዕቃ ዝርዝሩን ያድሱ',
  'Never updated':
      'ገና አልታደሰም',
  'Catalogue updated.':
      'የዕቃ ዝርዝሩ ታድሷል።',
  'Still offline — the saved catalogue is unchanged.':
      'አሁንም ኢንተርኔት የለም — የተቀመጠው ዝርዝር አልተቀየረም።',
  'Your shop':
      'ሱቅዎ',
  'Credit':
      'ዱቤ',
  'Receivables':
      'የሚሰበሰብ ዱቤ',
  'What customers owe you':
      'ደንበኞች ያለባቸው ዕዳ',
  'This device':
      'ይህ ስልክ',
  'Sign out':
      'ይውጡ',
  'Unsynced work is kept on this device':
      'ያልተላከ ስራ በዚህ ስልክ ላይ ይቀመጣል',
  'Sign out?':
      'መውጣት ይፈልጋሉ?',
  'You have work that has not synced yet. It stays on this device and will sync after you sign in again.':
      'ገና ያልተላከ ስራ አለ። በዚህ ስልክ ላይ ይቆያል፤ እንደገና ሲገቡ ይላካል።',
  'You will need a connection to sign back in.':
      'እንደገና ለመግባት ኢንተርኔት ያስፈልግዎታል።',
  'Cancel':
      'ይቅር',
  '{count} waiting':
      '{count} በመጠባበቅ ላይ',
  '{waiting} waiting, {attention} need attention':
      '{waiting} በመጠባበቅ ላይ፣ {attention} ትኩረት ይፈልጋሉ',
  'Last updated {when}':
      'ለመጨረሻ ጊዜ የታደሰው {when}',
  '{server} · sign out to use another':
      '{server} · ሌላ ለመጠቀም ይውጡ',
  'owner':
      'ባለቤት',
  'manager':
      'ስራ አስኪያጅ',
  'cashier':
      'ገንዘብ ተቀባይ',
  'storekeeper':
      'ዕቃ ጠባቂ',
  'store keeper':
      'ዕቃ ጠባቂ',
  'accountant':
      'ሂሳብ ሰራተኛ',
  'sales clerk':
      'ሻጭ',
  'viewer':
      'ተመልካች',

  // ------------------------------------------------------------------ //
  // lib/core/money.dart
  // ------------------------------------------------------------------ //
  'No due date':
      'የመክፈያ ቀን የለውም',
  'Due today':
      'የሚከፈለው ዛሬ ነው',
  'Due tomorrow':
      'የሚከፈለው ነገ ነው',
  '1 day overdue':
      '1 ቀን ዘግይቷል',
  '{days} days overdue':
      '{days} ቀናት ዘግይቷል',
  'Due in {days} days':
      'በ{days} ቀናት ውስጥ የሚከፈል',

  // ------------------------------------------------------------------ //
  // lib/screens/sale_screen.dart
  // ------------------------------------------------------------------ //
  'Sales already made':
      'የተደረጉ ሽያጮች',
  'Choose a customer before selling on credit.':
      'በዱቤ ከመሸጥዎ በፊት ደንበኛ ይምረጡ።',
  'The sale was not accepted.':
      'ሽያጩ ተቀባይነት አላገኘም።',
  'Receipt':
      'ደረሰኝ',
  'Search or scan a product':
      'ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ',
  'Not stocked':
      'ክምችት አይቆጠርለትም',
  'Nothing added yet':
      'ገና ምንም አልተጨመረም',
  'Search above, or scan a barcode.':
      'ከላይ ይፈልጉ፣ ወይም ባርኮድ ያንብቡ።',
  'Payment':
      'ክፍያ',
  'Received':
      'የተቀበሉት',
  'Walk-in customer':
      'ያልተመዘገበ ደንበኛ',
  'A customer is needed for credit':
      'ለዱቤ ደንበኛ ያስፈልጋል',
  'Optional for a cash sale':
      'ለጥሬ ገንዘብ ሽያጭ ግዴታ አይደለም',
  'Choose':
      'ይምረጡ',
  'Change':
      'ይቀይሩ',
  'Payment due':
      'የመክፈያ ቀን',
  'Without a due date this stays outstanding, but is never marked overdue.':
      'የመክፈያ ቀን ከሌለው ዕዳው ይቆያል፤ ግን ጊዜው እንዳለፈ አይቆጠርም።',
  'A reminder is scheduled for staff. Nothing is sent to the customer.':
      'ለሰራተኞች ማስታወሻ ይቀመጣል። ለደንበኛው ምንም አይላክም።',
  'Total':
      'ጠቅላላ',
  'On credit':
      'በዱቤ',
  'How many?':
      'ስንት?',
  'Set':
      'ያስቀምጡ',
  'Customer':
      'ደንበኛ',
  'Walk-in':
      'ያልተመዘገበ',
  'Name':
      'ስም',
  'Phone (optional)':
      'ስልክ (ግዴታ አይደለም)',
  'Saving…':
      'በማስቀመጥ ላይ…',
  'Save':
      'ያስቀምጡ',
  'Search by name or phone':
      'በስም ወይም በስልክ ይፈልጉ',
  'Add a new customer':
      'አዲስ ደንበኛ ይጨምሩ',
  'Needs a connection':
      'ኢንተርኔት ያስፈልጋል',
  'No matching customer':
      'የሚመሳሰል ደንበኛ የለም',
  'Try another name, or add them.':
      'ሌላ ስም ይሞክሩ፣ ወይም ይጨምሯቸው።',
  'Adding a customer needs a connection. Pick an existing one, or take cash for now.':
      'ደንበኛ ለመጨመር ኢንተርኔት ያስፈልጋል። ካሉት አንዱን ይምረጡ፣ ወይም ለአሁኑ በጥሬ ገንዘብ ይቀበሉ።',
  'Sale · {amount}':
      'ሽያጭ · {amount}',
  'Saved on this phone. It will sync when you are back online.':
      'በዚህ ስልክ ተቀምጧል። ኢንተርኔት ሲመለስ ይላካል።',
  'Sale {number} recorded. Change {change}.':
      'ሽያጭ {number} ተመዝግቧል። መልስ {change}።',
  'Sale {number} recorded.':
      'ሽያጭ {number} ተመዝግቧል።',
  '{quantity} on hand':
      '{quantity} በእጅ',
  'only {quantity} known':
      'የሚታወቀው {quantity} ብቻ',
  'Complete sale · {change} change':
      'ሽያጩን ይጨርሱ · መልስ {change}',
  'Complete sale · {total}':
      'ሽያጩን ይጨርሱ · {total}',
  'Change|money':
      'መልስ',
  'Cash':
      'ጥሬ ገንዘብ',
  'Telebirr':
      'ቴሌብር',
  'CBE Birr':
      'ሲቢኢ ብር',
  'Bank transfer':
      'የባንክ ዝውውር',
  'Today':
      'ዛሬ',
  'Tomorrow':
      'ነገ',
  'In 7 days':
      'በ7 ቀናት ውስጥ',
  'In 15 days':
      'በ15 ቀናት ውስጥ',
  'In 30 days':
      'በ30 ቀናት ውስጥ',
};
