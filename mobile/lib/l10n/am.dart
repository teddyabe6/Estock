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

  // ------------------------------------------------------------------ //
  // lib/models/sale.dart
  // ------------------------------------------------------------------ //
  'cash':
      'ጥሬ ገንዘብ',
  'bank transfer':
      'ባንክ ዝውውር',
  'telebirr':
      'ቴሌብር',
  'cbe birr':
      'ሲቢኢ ብር',
  'mobile money':
      'ሞባይል ገንዘብ',
  'card':
      'ካርድ',
  'cheque':
      'ቼክ',
  'credit note':
      'ዕዳ ቅነሳ',

  // ------------------------------------------------------------------ //
  // lib/widgets/common.dart
  // ------------------------------------------------------------------ //
  'voided':
      'ተሰርዟል',

  // ------------------------------------------------------------------ //
  // lib/screens/sale_detail_screen.dart
  // ------------------------------------------------------------------ //
  'Receipt copied. Paste it into a message to send it.':
      'ደረሰኙ ተቀድቷል። ለመላክ በመልዕክት ውስጥ ይለጥፉት።',
  'Void this sale?':
      'ይህ ሽያጭ ይሰረዝ?',
  'The goods go back on the shelf and the sale is kept as a record. Nothing is deleted.':
      'ዕቃዎቹ ወደ መደርደሪያ ይመለሳሉ፤ ሽያጩም እንደ መዝገብ ይቀመጣል። ምንም አይጠፋም።',
  'Why':
      'ምክንያት',
  'Void it':
      'ይሰረዝ',
  'Copy the receipt':
      'ደረሰኙን ይቅዱ',
  'This receipt needs a connection':
      'ይህ ደረሰኝ ኢንተርኔት ያስፈልገዋል',
  'The sale is safe on the server; the phone just cannot fetch it right now.':
      'ሽያጩ በሰርቨሩ ላይ በሰላም አለ፤ ስልኩ ብቻ አሁን ሊያመጣው አልቻለም።',
  'Could not open this sale':
      'ይህን ሽያጭ መክፈት አልተቻለም',
  'This sale was voided. Its stock went back and the record is kept for the audit trail.':
      'ይህ ሽያጭ ተሰርዟል። ዕቃዎቹ ተመልሰዋል፤ መዝገቡ ለኦዲት ይቀመጣል።',
  'Discount':
      'ቅናሽ',
  'Tax':
      'ታክስ',
  'Balance on credit':
      'በዱቤ የቀረ',
  'Returned':
      'የተመለሰ',
  'Thank you for your business.':
      'ስለገዙ እናመሰግናለን።',
  'Came back':
      'የተመለሱ ዕቃዎች',
  'For the books':
      'ለሂሳብ መዝገብ',
  'Cost of goods':
      'የዕቃዎቹ ወጪ',
  'Gross profit':
      'ጠቅላላ ትርፍ',
  'Sale-time cost snapshots, excluding tax':
      'በሽያጩ ጊዜ የነበረው ወጪ፣ ታክስን ሳይጨምር',
  'Take goods back':
      'ዕቃ መልሰው ይቀበሉ',
  'Void this sale':
      'ይህን ሽያጭ ይሰርዙ',
  'Taking part of it back keeps the sale; voiding reverses all of it.':
      'ከፊሉን መመለስ ሽያጩን አያጠፋም፤ መሰረዝ ግን ሙሉውን ሽያጭ ይቀለብሳል።',
  'Voiding reverses the whole sale and keeps the record.':
      'መሰረዝ ሙሉውን ሽያጭ ይቀለብሳል፤ መዝገቡ ግን ይቀመጣል።',
  'TIN {tin}':
      'ቲን {tin}',
  'Customer: {name}':
      'ደንበኛ፦ {name}',
  'Refunded by {method}':
      'በ{method} የተመለሰ',
  'Paid by {method}':
      'በ{method} የተከፈለ',
  'Sale':
      'ሽያጭ',
  'Sale {number}':
      'ሽያጭ {number}',
  '{amount} refunded':
      '{amount} ተመላሽ ተደርጓል',
  '{amount} off what was owed':
      'ከዕዳው {amount} ተቀንሷል',

  // ------------------------------------------------------------------ //
  // lib/screens/sales_history_screen.dart
  // ------------------------------------------------------------------ //
  'Customer or sale number':
      'ደንበኛ ወይም የሽያጭ ቁጥር',
  'With voided':
      'ከተሰረዙት ጋር',
  'All branches':
      'ሁሉም ቅርንጫፎች',
  'any date':
      'ማንኛውም ቀን',
  'Sales history needs a connection':
      'የሽያጭ ታሪክ ኢንተርኔት ያስፈልገዋል',
  'You can still sell: anything recorded offline waits on this phone and joins the history once it syncs.':
      'አሁንም መሸጥ ይችላሉ፤ ያለ ኢንተርኔት የተመዘገበው በዚህ ስልክ ይቆያል፣ ሲላክም ወደ ታሪኩ ይገባል።',
  'No sales yet':
      'እስካሁን ሽያጭ የለም',
  'Nothing sold in this period':
      'በዚህ ጊዜ ውስጥ ምንም አልተሸጠም',
  'Your first sale will appear here.':
      'የመጀመሪያው ሽያጭዎ እዚህ ይታያል።',
  'Try a longer period.':
      'ረዘም ያለ ጊዜ ይሞክሩ።',
  '7 days':
      '7 ቀናት',
  '30 days':
      '30 ቀናት',
  'All':
      'ሁሉም',
  'First {count} of {total} · {amount} shown':
      'ከ{total} የመጀመሪያዎቹ {count} · {amount} ይታያል',
  'sale':
      'ሽያጭ',
  '{first} + {rest} more':
      '{first} እና ሌሎች {rest}',
  '{amount} on credit':
      '{amount} በዱቤ',
  '{amount} returned':
      '{amount} ተመልሷል',

  // ------------------------------------------------------------------ //
  // lib/screens/sale_return_screen.dart
  // ------------------------------------------------------------------ //
  'No connection. A return moves stock and money, so it cannot wait in the outbox.':
      'ኢንተርኔት የለም። መመለስ ዕቃንና ገንዘብን አብሮ ስለሚያንቀሳቅስ በስልኩ ላይ ቆይቶ መላክ አይችልም።',
  'A return needs a connection':
      'መመለስ ኢንተርኔት ያስፈልገዋል',
  'It moves stock and money together, so it cannot wait in the outbox the way a sale can.':
      'ዕቃንና ገንዘብን አብሮ ስለሚያንቀሳቅስ እንደ ሽያጭ በስልኩ ላይ ቆይቶ መላክ አይችልም።',
  'Nothing left to come back':
      'የሚመለስ ምንም የለም',
  'Every line of this sale has already been returned.':
      'የዚህ ሽያጭ ዕቃዎች በሙሉ ተመልሰዋል።',
  'Type how many of each are coming back. Anything not fit to sell again still comes back on the ledger and is then written off, so the loss has a reason.':
      'ከእያንዳንዱ ስንት እንደሚመለስ ይጻፉ። ዳግም ለሽያጭ የማይሆን ዕቃም በመዝገቡ ላይ ይመለሳል፤ ከዚያም እንደ ኪሳራ ይመዘገባል፣ ስለዚህ ኪሳራው ምክንያት ይኖረዋል።',
  'Why it is coming back':
      'የሚመለስበት ምክንያት',
  'e.g. wrong size':
      'ለምሳሌ፦ የተሳሳተ መጠን',
  'Type what is coming back':
      'የሚመለሰውን ይጻፉ',
  'Say why it is coming back':
      'የሚመለስበትን ምክንያት ይጻፉ',
  'Fit to sell again':
      'ዳግም ለሽያጭ ይሆናል',
  'Goes back on the shelf':
      'ወደ መደርደሪያ ይመለሳል',
  'Comes back and is written off':
      'ይመለሳል፤ እንደ ኪሳራ ይመዘገባል',
  '{amount} back':
      '{amount} ተመልሷል',
  'Take back {amount} of goods':
      'የ{amount} ዕቃ መልሰው ይቀበሉ',
  '{quantity} can come back':
      '{quantity} መመለስ ይቻላል',
  '{amount} each':
      'እያንዳንዱ {amount}',
  '{quantity} already back':
      '{quantity} ቀድሞ ተመልሷል',
  'Only {quantity} of this line can come back; that is what will be taken.':
      'ከዚህ ዕቃ መመለስ የሚቻለው {quantity} ብቻ ነው፤ የሚወሰደውም ያ ነው።',
  'All|every one':
      'ሁሉንም',

  // ------------------------------------------------------------------ //
  // lib/l10n/strings.dart
  // ------------------------------------------------------------------ //
  'pcs|unit':
      'ፍሬ',
  'pc|unit':
      'ፍሬ',
  'piece|unit':
      'ፍሬ',
  'kg|unit':
      'ኪ.ግ',
  'g|unit':
      'ግራም',
  'bag|unit':
      'ከረጢት',
  'litre|unit':
      'ሊትር',
  'l|unit':
      'ሊትር',
  'ml|unit':
      'ሚ.ሊ',
  'box|unit':
      'ሳጥን',
  'bottle|unit':
      'ጠርሙስ',
  'sack|unit':
      'ጆንያ',
  'pack|unit':
      'ፓኬት',
  'carton|unit':
      'ካርቶን',
  'dozen|unit':
      'ደርዘን',
  'm|unit':
      'ሜትር',
  'metre|unit':
      'ሜትር',
  'pair|unit':
      'ጥንድ',
  'roll|unit':
      'ጥቅል',
  'quintal|unit':
      'ኩንታል',
  'can|unit':
      'ጣሳ',
  'tin|unit':
      'ጣሳ',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_screen.dart
  // ------------------------------------------------------------------ //
  'Update stock':
      'ክምችት ያዘምኑ',
  'What happened?':
      'ምን ተፈጠረ?',
  'Search stock':
      'ክምችት ይፈልጉ',
  'No category':
      'ምድብ የሌላቸው',
  'Needs restocking':
      'መሞላት ያለባቸው',
  'Sort and filter':
      'መደርደርና ማጣራት',
  'Category':
      'ምድብ',
  'Any category':
      'ማንኛውም ምድብ',
  'Done':
      'ተከናውኗል',
  'Count what is on the shelves':
      'በመደርደሪያው ላይ ያለውን ይቁጠሩ',
  'Nothing in this category needs restocking here.':
      'በዚህ ምድብ ውስጥ እዚህ መሞላት ያለበት የለም።',
  'Pick another category, or clear the filter.':
      'ሌላ ምድብ ይምረጡ፣ ወይም ማጣሪያውን ያጽዱ።',
  'Nothing needs restocking':
      'መሞላት ያለበት የለም',
  'Every tracked product is above its reorder level at every branch.':
      'ክምችቱ የሚቆጠር ዕቃ ሁሉ በሁሉም ቅርንጫፍ ከማዘዣ ደረጃው በላይ ነው።',
  'Every tracked product is above its reorder level here.':
      'ክምችቱ የሚቆጠር ዕቃ ሁሉ እዚህ ከማዘዣ ደረጃው በላይ ነው።',
  'Nothing matches that':
      'የሚመሳሰል የለም',
  'Try part of the name — or, if it is new, add it.':
      'የስሙን ከፊል ይሞክሩ — አዲስ ከሆነ ደግሞ ይጨምሩት።',
  'Try part of the name, the SKU, or scan the barcode.':
      'የስሙን ከፊል ወይም የዕቃ ኮዱን ይሞክሩ፣ ወይም ባርኮዱን ያንብቡ።',
  'No products':
      'ዕቃ የለም',
  'Products appear here once they are added.':
      'ዕቃዎች ሲጨመሩ እዚህ ይታያሉ።',
  'A delivery arrived':
      'ዕቃ ገባ',
  'Add what came in, and what it cost':
      'የገባውንና ዋጋውን ይመዝግቡ',
  'Count a shelf':
      'መደርደሪያ ይቁጠሩ',
  'Write down what is really there':
      'በትክክል ያለውን ይመዝግቡ',
  'Something broke or went missing':
      'የተሰበረ ወይም የጠፋ ዕቃ',
  'Take it off the books, with a reason':
      'ከምክንያቱ ጋር ከመዝገብ ያስወጡት',
  'Move between branches':
      'በቅርንጫፎች መካከል ማዘዋወር',
  'Ask another branch, or take up what is waiting':
      'ሌላ ቅርንጫፍ ይጠይቁ፣ ወይም የሚጠብቀውን ይመልከቱ',
  'Start selling something new':
      'አዲስ ዕቃ መሸጥ ይጀምሩ',
  'Add a product you do not have yet':
      'እስካሁን የሌለዎትን ዕቃ ይጨምሩ',
  'A–Z':
      'በስም',
  'Most urgent':
      'በጣም አስቸኳይ',
  'Fewest here':
      'ብዛቱ ያነሰ መጀመሪያ',
  'Most here':
      'ብዛቱ የበዛ መጀመሪያ',
  'By category':
      'በምድብ',
  'Order|sort':
      'ቅደም ተከተል',
  'One move between branches is waiting for you':
      'አንድ የቅርንጫፎች ዝውውር እርስዎን ይጠብቃል',
  '{count} moves between branches are waiting for you':
      '{count} የቅርንጫፎች ዝውውሮች እርስዎን ይጠብቃሉ',
  '{branch} has nothing recorded':
      'በ{branch} ምንም አልተመዘገበም',
  '{count} branches have nothing recorded':
      'በ{count} ቅርንጫፎች ምንም አልተመዘገበም',
  '1 branch short':
      '1 ቅርንጫፍ አጥሯል',
  '{count} branches short':
      '{count} ቅርንጫፎች አጥሯቸዋል',
  'None left at {branch}':
      '{branch} ላይ አልቋል',
  'Down to {quantity} {unit} at {branch}':
      '{branch} ላይ {quantity} {unit} ብቻ ቀርቷል',
  '{quantity} {unit} at other branches':
      'በሌሎች ቅርንጫፎች {quantity} {unit}',
  'Nothing in {category}':
      'በ{category} ውስጥ ምንም የለም',
  'Add “{name}” as a new product':
      '“{name}”ን እንደ አዲስ ዕቃ ይጨምሩ',
  'Figures from {time}':
      'አሃዞቹ የ{time} ናቸው',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_product_screen.dart
  // ------------------------------------------------------------------ //
  'Which one?':
      'የትኛው?',
  'Change its name, unit or kind':
      'ስሙን፣ መለኪያውን ወይም ዓይነቱን ይቀይሩ',
  'Not in the catalogue':
      'በዕቃ ዝርዝሩ ውስጥ የለም',
  'This product is no longer on this phone.':
      'ይህ ዕቃ ከአሁን በኋላ በዚህ ስልክ ላይ የለም።',
  'Set a price':
      'ዋጋ ያስቀምጡ',
  'Change price':
      'ዋጋ ይቀይሩ',
  'Broke or missing':
      'የተሰበረ ወይም የጠፋ',
  'Ask a branch':
      'ቅርንጫፍ ይጠይቁ',
  'Where it is':
      'የት እንዳለ',
  'What happened to it':
      'ምን እንደደረሰበት',
  'The history needs a connection.':
      'ታሪኩ ኢንተርኔት ያስፈልገዋል።',
  'Nothing has happened to it yet.':
      'እስካሁን ምንም አልደረሰበትም።',
  'Loading…':
      'በመጫን ላይ…',
  'Show earlier':
      'የቀደሙትን ያሳዩ',
  'does not stock it':
      'እዚያ አይሸጥም',
  'across {count} branches':
      'በ{count} ቅርንጫፎች',
  'on hand':
      'በእጅ',
  'at {branch}':
      '{branch} ላይ',
  'this branch':
      'ይህ ቅርንጫፍ',
  'No price yet':
      'ገና ዋጋ የለውም',
  'Sells for {price} a {unit}':
      'አንድ {unit} በ{price} ይሸጣል',
  'Delivery':
      'ገቢ ዕቃ',
  'Counted':
      'ተቆጥሯል',
  'Sold':
      'ተሸጧል',
  'Came back from a customer':
      'ከደንበኛ ተመልሷል',
  'Sent back to the supplier':
      'ለአቅራቢው ተመልሷል',
  'Sent to another branch':
      'ወደ ሌላ ቅርንጫፍ ተልኳል',
  'Arrived from another branch':
      'ከሌላ ቅርንጫፍ ገብቷል',
  'Corrected':
      'ተስተካክሏል',
  'Broke or went off':
      'ተሰብሯል ወይም ተበላሽቷል',
  'Lost or stolen':
      'ጠፍቷል ወይም ተሰርቋል',
  'Sale cancelled':
      'ሽያጩ ተሰርዟል',
  '{branch} (here)':
      '{branch} (እዚህ)',
  '{quantity} left':
      '{quantity} ቀርቷል',

  // ------------------------------------------------------------------ //
  // lib/screens/notifications_screen.dart
  // ------------------------------------------------------------------ //
  'No connection — it is still unread.':
      'ኢንተርኔት የለም — አሁንም እንዳልተነበበ ነው።',
  'Mark all read':
      'ሁሉም ተነብቧል',
  'No connection':
      'ኢንተርኔት የለም',
  'Notices are kept on the server. Pull down to try again once you are back online.':
      'ማሳወቂያዎቹ በሰርቨሩ ላይ ይቀመጣሉ። ኢንተርኔት ሲመለስ እንደገና ለመሞከር ወደ ታች ይጎትቱ።',
  'Nothing yet':
      'እስካሁን ምንም የለም',
  'Requests from your shop page, questions from buyers and low-stock warnings land here.':
      'ከሱቅ ገጽዎ የሚመጡ ትዕዛዞች፣ የገዢዎች ጥያቄዎች እና የክምችት ማነስ ማስጠንቀቂያዎች እዚህ ይደርሳሉ።',

  // ------------------------------------------------------------------ //
  // lib/screens/pending_screen.dart
  // ------------------------------------------------------------------ //
  'Try now':
      'አሁን ይሞክሩ',
  'Nothing is waiting on this device.':
      'በዚህ ስልክ ላይ የሚጠብቅ ነገር የለም።',
  'Needs your attention':
      'የእርስዎን ትኩረት የሚሹ',
  'These could not be saved. Nothing has been posted to your records, and nothing has been thrown away.':
      'እነዚህ ሊቀመጡ አልቻሉም። ወደ መዝገብዎ የገባ ነገር የለም፤ የተጣለም ነገር የለም።',
  'Waiting for a connection':
      'ኢንተርኔት በመጠበቅ ላይ',
  'Recently synced':
      'በቅርቡ የተላኩ',
  'Saved to your records':
      'በመዝገብዎ ተቀምጧል',
  'The server refused this.':
      'ሰርቨሩ ይህን አልተቀበለም።',
  'Discard':
      'ይጣል',
  'Try again':
      'እንደገና ይሞክሩ',
  'Captured {time}':
      '{time} ላይ የተመዘገበ',
  'tried {times}':
      '{times} ተሞክሯል',
  'Saved as {reference}':
      'እንደ {reference} ተቀምጧል',
};
