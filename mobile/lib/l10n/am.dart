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
  'Where Suqe runs: the address its computer shows':
      'ሱቄ የሚሰራበት፦ ኮምፒውተሩ የሚያሳየው አድራሻ',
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
  'Could not reach {server}. Check the address, that Suqe is running on that computer, and that this phone is on the same Wi-Fi.':
      '{server} አልተገኘም። አድራሻውን ይፈትሹ። ኮምፒውተሩ ላይ ሱቄ መከፈቱን፣ ስልኩም በዚያው Wi-Fi መሆኑን ይፈትሹ።',
  'Could not reach {server}. Check the address (it usually ends in :8000), that Suqe is running on that computer, and that this phone is on the same Wi-Fi.':
      '{server} አልተገኘም። አድራሻው ብዙ ጊዜ በ:8000 ያበቃል። ኮምፒውተሩ ላይ ሱቄ መከፈቱን፣ ስልኩም በዚያው Wi-Fi መሆኑን ይፈትሹ።',

  // ------------------------------------------------------------------ //
  // lib/screens/shell_screen.dart
  // ------------------------------------------------------------------ //
  'This account is read-only. Your data is safe — subscribe to record new transactions.':
      'ለማየት ብቻ ይቻላል። መረጃዎ ደህና ነው። እንደገና ለመሸጥ ይክፈሉ።',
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
      'አላፊ ደንበኛ',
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
      'አላፊ',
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
      'ሽያጩ አልጠፋም። ኢንተርኔት ሲመጣ እንደገና ይሞክሩ።',
  'Could not open this sale':
      'ይህን ሽያጭ መክፈት አልተቻለም',
  'This sale was voided. Its stock went back and the record is kept for the audit trail.':
      'ይህ ሽያጭ ተሰርዟል። ዕቃዎቹ ተመልሰዋል፤ መረጃው ግን ተቀምጧል።',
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
      'አሁንም መሸጥ ይችላሉ። የሸጡት በስልኩ ይቆያል፤ ኢንተርኔት ሲመጣ ይላካል።',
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
      'ኢንተርኔት የለም። ተመላሽ ለመመዝገብ ኢንተርኔት ያስፈልጋል።',
  'A return needs a connection':
      'መመለስ ኢንተርኔት ያስፈልገዋል',
  'It moves stock and money together, so it cannot wait in the outbox the way a sale can.':
      'ተመላሽ ለመመዝገብ ኢንተርኔት ያስፈልጋል።',
  'Nothing left to come back':
      'የሚመለስ ምንም የለም',
  'Every line of this sale has already been returned.':
      'የዚህ ሽያጭ ዕቃዎች በሙሉ ተመልሰዋል።',
  'Type how many of each are coming back. Anything not fit to sell again still comes back on the ledger and is then written off, so the loss has a reason.':
      'ስንት እንደሚመለስ ይጻፉ። ለሽያጭ የማይሆን ዕቃም ይመለሳል፤ ከዚያ እንደ ኪሳራ ይያዛል።',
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
      'ክምችት ይመዝግቡ',
  'What happened?':
      'ምን ተፈጠረ?',
  'Search stock':
      'ክምችት ይፈልጉ',
  'No category':
      'ዓይነት የሌላቸው',
  'Needs restocking':
      'መሞላት ያለባቸው',
  'Sort and filter':
      'መደርደርና ማጣራት',
  'Category':
      'ዓይነት',
  'Any category':
      'ማንኛውም ዓይነት',
  'Done':
      'ተከናውኗል',
  'Count what is on the shelves':
      'በመደርደሪያው ላይ ያለውን ይቁጠሩ',
  'Nothing in this category needs restocking here.':
      'ከዚህ ዓይነት እዚህ መሞላት ያለበት የለም።',
  'Pick another category, or clear the filter.':
      'ሌላ ዓይነት ይምረጡ፣ ወይም ሁሉንም ያሳዩ።',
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
  'Count a shelf':
      'መደርደሪያ ይቁጠሩ',
  'Write down what is really there':
      'በትክክል ያለውን ይመዝግቡ',
  'Something broke or went missing':
      'የተሰበረ ወይም የጠፋ ዕቃ',
  'Take it off the books, with a reason':
      'እንደ ኪሳራ ይመዝግቡት፤ ምክንያቱን ይጻፉ',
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
      'በዓይነት',
  'Order|sort':
      'ቅደም ተከተል',
  'One move between branches is waiting for you':
      'አንድ የቅርንጫፎች ዝውውር እርስዎን ይጠብቃል',
  '{count} moves between branches are waiting for you':
      '{count} የቅርንጫፎች ዝውውሮች እርስዎን ይጠብቃሉ',
  '{branch} has nothing recorded':
      '{branch} ላይ ምንም አልተመዘገበም',
  '{count} branches have nothing recorded':
      '{count} ቅርንጫፎች ላይ ምንም አልተመዘገበም',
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
      '{category} ውስጥ ምንም የለም',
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
      'ማሳወቂያዎችን ለማየት ኢንተርኔት ያስፈልጋል። ኢንተርኔት ሲመጣ ወደ ታች ይጎትቱ።',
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
      'እነዚህ አልተመዘገቡም። ምንም ነገር አልጠፋም።',
  'Waiting for a connection':
      'ኢንተርኔት በመጠበቅ ላይ',
  'Recently synced':
      'በቅርቡ የተላኩ',
  'Saved to your records':
      'ተመዝግቧል',
  'The server refused this.':
      'ይህ ተቀባይነት አላገኘም።',
  'Sign in again to finish sending this.':
      'ይህን ለመላክ እንደገና ይግቡ።',
  'Suqe could not take this just now. It will be sent again.':
      'ሱቄ አሁን ሊቀበለው አልቻለም። እንደገና ይላካል።',
  'Suqe could not save this, even after several tries.':
      'ሱቄ ከብዙ ሙከራ በኋላም ሊያስቀምጠው አልቻለም።',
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

  // ------------------------------------------------------------------ //
  // lib/screens/customers_screen.dart
  // ------------------------------------------------------------------ //
  'Add':
      'ይጨምሩ',
  'Name, phone or business':
      'ስም፣ ስልክ ወይም ድርጅት',
  'No connection: these are the customers saved on this phone, without what they owe.':
      'ኢንተርኔት የለም፦ እነዚህ በዚህ ስልክ የተቀመጡ ደንበኞች ናቸው፤ ዕዳቸው አይታይም።',
  'No customers yet':
      'እስካሁን ደንበኛ የለም',
  'Nobody matches that':
      'የሚመሳሰል ሰው የለም',
  'Add the people who buy on credit, or who come back often.':
      'በዱቤ የሚገዙትን ወይም ደጋግመው የሚመጡትን ይጨምሩ።',
  'Try part of the name or the number.':
      'የስሙን ከፊል ወይም ቁጥሩን ይሞክሩ።',
  'This phone has nothing to open that with.':
      'ይህ ስልክ ያንን የሚከፍትበት መተግበሪያ የለውም።',
  'Change their details':
      'ዝርዝራቸውን ይቀይሩ',
  'Not found':
      'አልተገኘም',
  'This customer is not on this phone. Try again with a connection.':
      'ይህ ደንበኛ በዚህ ስልክ ላይ የለም። ኢንተርኔት ሲኖር እንደገና ይሞክሩ።',
  'Telegram':
      'ቴሌግራም',
  'No connection: what they owe and what they bought show when you are back online.':
      'ኢንተርኔት የለም፦ ዕዳቸውና የገዙት ኢንተርኔት ሲመለስ ይታያል።',
  'What they owe':
      'ያለባቸው ዕዳ',
  'Nothing yet.':
      'እስካሁን ምንም የለም።',
  'owes {amount}':
      'ዕዳ {amount}',
  'Add a customer':
      'ደንበኛ ይጨምሩ',
  'Add “{name}” as a new customer':
      '“{name}”ን እንደ አዲስ ደንበኛ ይጨምሩ',
  'Owes {amount}':
      '{amount} ዕዳ አለባቸው',
  'Owes nothing':
      'ዕዳ የለባቸውም',
  'May owe up to {amount}':
      'እስከ {amount} ድረስ ዕዳ መያዝ ይችላሉ',
  'past that: {rule}':
      'ከዚያ በላይ፦ {rule}',
  'Call {phone}':
      '{phone} ይደውሉ',
  'What they bought':
      'የገዙት',
  'What they bought ({count})':
      'የገዙት ({count})',
  '{amount} still owing':
      '{amount} ገና ያልተከፈለ',
  'Show all {count}':
      'ሁሉንም {count} ያሳዩ',
  'The shop’s usual rule':
      'የሱቁ የተለመደ ደንብ',
  'Warn me, but let the sale go':
      'ያስጠንቅቁኝ፣ ግን ሽያጩ ይለፍ',
  'A manager has to allow it':
      'ሥራ አስኪያጅ መፍቀድ አለበት',
  'Do not allow it':
      'አይፈቀድ',

  // ------------------------------------------------------------------ //
  // lib/screens/credit_screen.dart
  // ------------------------------------------------------------------ //
  'No supplier named':
      'አቅራቢ አልተጠቀሰም',
  'Not named':
      'ስም አልተጠቀሰም',
  'What you owe suppliers':
      'ለአቅራቢዎች ያለብዎት ዕዳ',
  'You owe':
      'ያለብዎት ዕዳ',
  'Owed to you':
      'ሊከፈልዎ የሚገባ',
  'Which supplier?':
      'የትኛው አቅራቢ?',
  'Who are you looking for?':
      'ማንን ይፈልጋሉ?',
  'Credit needs a connection':
      'ዱቤ ኢንተርኔት ያስፈልገዋል',
  'Balances are not stored on the phone, so they are never shown out of date.':
      'ቀሪ ሂሳቦች በስልኩ ላይ አይቀመጡም፤ ስለዚህ ያረጀ መረጃ አይታይም።',
  'Nothing here':
      'እዚህ ምንም የለም',
  'No balances match this view.':
      'ከዚህ ምርጫ ጋር የሚሄድ ቀሪ ሂሳብ የለም።',
  'Outstanding':
      'ያልተከፈሉ',
  'Due soon':
      'በቅርቡ የሚደርሱ',
  'Paid':
      'የተከፈሉ',
  'paid':
      'ተከፍሏል',
  'overdue':
      'ጊዜው አልፏል',
  'outstanding':
      'ያልተከፈለ',
  'partially paid':
      'በከፊል የተከፈለ',

  // ------------------------------------------------------------------ //
  // lib/screens/credit_detail_screen.dart
  // ------------------------------------------------------------------ //
  'Why?':
      'ለምን?',
  'Taken twice by mistake, say':
      'ለምሳሌ፦ በስህተት ሁለት ጊዜ ተወስዷል',
  'Undo it':
      'ይቀልበስ',
  'When should it be paid?':
      'መቼ መከፈል አለበት?',
  'Due date moved.':
      'የመክፈያ ቀኑ ተቀይሯል።',
  'Noted. This does not change the balance.':
      'ተመዝግቧል። ይህ ቀሪ ሂሳቡን አይቀይርም።',
  'No connection. Money owed is never kept on the phone, so this has to wait until you are back online.':
      'ኢንተርኔት የለም። የዕዳ መረጃ በስልኩ ላይ ፈጽሞ አይቀመጥም፤ ስለዚህ ኢንተርኔት እስኪመለስ መጠበቅ አለበት።',
  'Their details':
      'ዝርዝራቸው',
  'A balance is never kept on the phone, so it is never shown — or changed — out of date.':
      'ቀሪ ሂሳብ በስልኩ ላይ ፈጽሞ አይቀመጥም፤ ስለዚህ ያረጀ መረጃ አይታይም — አይቀየርምም።',
  'This balance is no longer there.':
      'ይህ ቀሪ ሂሳብ ከአሁን በኋላ የለም።',
  'Nothing owing':
      'ምንም ዕዳ የለም',
  'Paid in full':
      'ሙሉ በሙሉ ተከፍሏል',
  'Pay them':
      'ይክፈሏቸው',
  'Take a payment':
      'ክፍያ ይቀበሉ',
  'Log a call':
      'ጥሪ ይመዝግቡ',
  'Change the date':
      'ቀኑን ይቀይሩ',
  'Paid so far':
      'እስካሁን የተከፈለ',
  'Nothing has been paid yet.':
      'እስካሁን ምንም አልተከፈለም።',
  'Undo':
      'ይቀልብሱ',
  'What has been said':
      'የተባለው',
  'Nothing logged yet.':
      'እስካሁን የተመዘገበ የለም።',
  'How much':
      'ምን ያህል',
  'More than is owed. Pay the balance, or less.':
      'ከዕዳው ይበልጣል። ቀሪውን ወይም ከዚያ ያነሰ ይክፈሉ።',
  'More than is owed. Take the balance, or less.':
      'ከዕዳው ይበልጣል። ቀሪውን ወይም ከዚያ ያነሰ ይቀበሉ።',
  'All of it':
      'ሙሉውን',
  'How you paid':
      'እንዴት እንደከፈሉ',
  'How it came':
      'እንዴት እንደመጣ',
  'Note':
      'ማስታወሻ',
  'optional — a receipt number, say':
      'ግዴታ አይደለም — ለምሳሌ የደረሰኝ ቁጥር',
  'Type what you paid':
      'የከፈሉትን ይጻፉ',
  'Type what they handed over':
      'የሰጡትን ይጻፉ',
  'How much did they promise':
      'ምን ያህል ለመክፈል ቃል ገቡ',
  'optional':
      'ግዴታ አይደለም',
  'optional — what they said':
      'ግዴታ አይደለም — ያሉት',
  'Log it':
      'ይመዝገብ',
  'Paid in full. Nothing left on this one.':
      'ሙሉ በሙሉ ተከፍሏል። በዚህ ላይ የቀረ የለም።',
  '{amount} paid':
      '{amount} ተከፍሏል',
  '{amount} taken':
      '{amount} ተቀብለዋል',
  'Undo this payment?':
      'ይህ ክፍያ ይቀልበስ?',
  'It goes back onto what you owe them.':
      'ያለብዎት ዕዳ ላይ ተመልሶ ይደመራል።',
  'It goes back onto what you owe {name}.':
      'ለ{name} ያለብዎት ዕዳ ላይ ተመልሶ ይደመራል።',
  'It goes back onto what they owe.':
      'ያለባቸው ዕዳ ላይ ተመልሶ ይደመራል።',
  'It goes back onto what {name} owes.':
      '{name} ያለባቸው ዕዳ ላይ ተመልሶ ይደመራል።',
  'Undone. {amount} is owing again.':
      'ተቀልብሷል። {amount} እንደገና ዕዳ ሆኗል።',
  '{paid} paid of {total}':
      'ከ{total} ውስጥ {paid} ተከፍሏል',
  'You owe them {amount} more on one other delivery':
      'በሌላ አንድ ገቢ ዕቃ ተጨማሪ {amount} ዕዳ አለብዎት',
  'You owe them {amount} more on {count} other deliveries':
      'በሌሎች {count} ገቢ ዕቃዎች ተጨማሪ {amount} ዕዳ አለብዎት',
  'Also owes {amount} on one other sale':
      'በሌላ አንድ ሽያጭ ተጨማሪ {amount} ዕዳ አለባቸው',
  'Also owes {amount} on {count} other sales':
      'በሌሎች {count} ሽያጮች ተጨማሪ {amount} ዕዳ አለባቸው',
  'undone — {reason}':
      'ተቀልብሷል — {reason}',
  'no reason given':
      'ምክንያት አልተሰጠም',
  'promised {amount} by {date}':
      'እስከ {date} {amount} ለመክፈል ቃል ገብተዋል',
  'promised {amount}':
      '{amount} ለመክፈል ቃል ገብተዋል',
  '{amount} owing':
      '{amount} ዕዳ',
  'That is more than is owed':
      'ይህ ከዕዳው ይበልጣል',
  'Pay {amount}':
      '{amount} ይክፈሉ',
  'Take {amount}':
      '{amount} ይቀበሉ',
  'Called them':
      'ተደውሎላቸዋል',
  'Sent a message':
      'መልዕክት ተልኮላቸዋል',
  'They promised to pay':
      'ለመክፈል ቃል ገብተዋል',
  'Just a note':
      'ማስታወሻ ብቻ',

  // ------------------------------------------------------------------ //
  // lib/screens/customer_form_screen.dart
  // ------------------------------------------------------------------ //
  'Give them a name first':
      'መጀመሪያ ስም ይስጧቸው',
  'Check the email address':
      'የኢሜይል አድራሻውን ያረጋግጡ',
  'Check the most they may owe':
      'የዕዳ ገደቡን ያረጋግጡ',
  'Nothing has changed':
      'ምንም አልተቀየረም',
  'Save the changes':
      'ለውጦቹን ያስቀምጡ',
  'Add them without a phone number':
      'ያለ ስልክ ቁጥር ይጨምሯቸው',
  'Add this customer':
      'ይህን ደንበኛ ይጨምሩ',
  'No connection. A customer is not kept on the phone until the server has them, so this has to wait until you are back online.':
      'ኢንተርኔት የለም። አዲስ ደንበኛ ለመጨመር ኢንተርኔት ያስፈልጋል።',
  'Their name':
      'ስማቸው',
  'Yonas Alemu, say':
      'ለምሳሌ፦ ዮናስ አለሙ',
  'Phone number':
      'ስልክ ቁጥር',
  'How you find them again, and call about money owed':
      'እንደገና ለማግኘትና ስለ ዕዳ ለመደወል',
  'Open them':
      'መዝገቡን ይክፈቱ',
  'Their business':
      'ድርጅታቸው',
  'optional — for a shop or a company':
      'ግዴታ አይደለም — ለሱቅ ወይም ለድርጅት',
  'Where they are':
      'አድራሻቸው',
  'Bole, near Edna Mall':
      'ቦሌ፣ ኤድና ሞል አጠገብ',
  'optional — for deliveries':
      'ግዴታ አይደለም — ለማድረስ',
  'Anything to remember':
      'የሚታወስ ነገር',
  'Pays on Fridays, say':
      'ለምሳሌ፦ አርብ አርብ ይከፍላሉ',
  'Fewer details':
      'ያነሰ ዝርዝር',
  'More details':
      'ተጨማሪ ዝርዝር',
  'Telegram username':
      'የቴሌግራም ስም',
  'That is not an email address':
      'ይህ የኢሜይል አድራሻ አይደለም',
  'The most they may owe':
      'ከፍተኛው የዕዳ ገደብ',
  'Leave it empty for no limit':
      'ገደብ ከሌለው ባዶ ይተዉት',
  'If a sale takes them past it':
      'ሽያጭ ከገደቡ ካሳለፋቸው',
  'Saved.':
      'ተቀምጧል።',
  'Added {name}.':
      '{name} ተጨምረዋል።',
  'Change {name}':
      '{name} — ማስተካከያ',
  'A new customer':
      'አዲስ ደንበኛ',
  '{name} already has this number.':
      'ይህ ቁጥር የ{name} ነው።',

  // ------------------------------------------------------------------ //
  // lib/screens/suppliers_screen.dart
  // ------------------------------------------------------------------ //
  'Name, phone or who you deal with':
      'ስም፣ ስልክ ወይም የሚያገኟቸው ሰው',
  'Suppliers need a connection':
      'አቅራቢዎች ኢንተርኔት ያስፈልጋቸዋል',
  'Pull down to try again once you are back online.':
      'ኢንተርኔት ሲመለስ እንደገና ለመሞከር ወደ ታች ይጎትቱ።',
  'No suppliers yet':
      'እስካሁን አቅራቢ የለም',
  'Add the people you buy from, so deliveries and what you owe them say who.':
      'የሚገዙባቸውን ሰዎች ይጨምሩ፤ ገቢ ዕቃዎችና ዕዳዎች የማን እንደሆኑ እንዲታወቅ።',
  'Supplier':
      'አቅራቢ',
  'This supplier is no longer there.':
      'ይህ አቅራቢ ከአሁን በኋላ የለም።',
  'What you owe them':
      'ያለብዎት ዕዳ',
  'Nothing recorded yet.':
      'እስካሁን የተመዘገበ የለም።',
  'you owe {amount}':
      'ያለብዎት {amount}',
  'Add a supplier':
      'አቅራቢ ይጨምሩ',
  'Add “{name}” as a new supplier':
      '“{name}”ን እንደ አዲስ አቅራቢ ይጨምሩ',
  'You deal with {name}':
      'የሚያገኟቸው፦ {name}',
  'You owe them {amount}':
      '{amount} ዕዳ አለብዎት',
  'You owe them nothing':
      'ምንም ዕዳ የለብዎትም',
  'What they delivered':
      'ያስገቡት ዕቃ',
  'What they delivered ({count})':
      'ያስገቡት ዕቃ ({count})',
  '{amount} still owed':
      '{amount} ገና ያልተከፈለ',
  '{first} and {rest} more':
      '{first} እና ሌሎች {rest}',

  // ------------------------------------------------------------------ //
  // lib/screens/supplier_form_screen.dart
  // ------------------------------------------------------------------ //
  'Add this supplier':
      'ይህን አቅራቢ ይጨምሩ',
  'No connection. A supplier is not kept on the phone until the server has them, so this has to wait until you are back online.':
      'ኢንተርኔት የለም። አዲስ አቅራቢ ለመጨመር ኢንተርኔት ያስፈልጋል።',
  'What are they called?':
      'ስማቸው ማን ነው?',
  'Highland Grain Suppliers, say':
      'ለምሳሌ፦ ሀይላንድ የእህል አቅራቢዎች',
  'For a short delivery, or a payment due':
      'ዕቃ ሲጎድል ወይም ክፍያ ሲደርስ',
  'Who you deal with there':
      'እዚያ የሚያገኟቸው ሰው',
  'optional — the person who answers that phone':
      'ግዴታ አይደለም — ያንን ስልክ የሚያነሳው ሰው',
  'Merkato, near the bus station':
      'መርካቶ፣ አውቶቡስ ተራ አጠገብ',
  'Delivers on Tuesdays, say':
      'ለምሳሌ፦ ማክሰኞ ማክሰኞ ያደርሳሉ',
  'Their TIN':
      'የግብር ከፋይ መለያ ቁጥራቸው (ቲን)',
  'for tax invoices':
      'ለታክስ ደረሰኞች',
  'A new supplier':
      'አዲስ አቅራቢ',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_receive_screen.dart
  // ------------------------------------------------------------------ //
  'Add what arrived':
      'የገባውን ይጨምሩ',
  'Type how many arrived':
      'ስንት እንደገባ ይጻፉ',
  'Type what each one cost':
      'የእያንዳንዱን ዋጋ ይጻፉ',
  'Paid is more than the delivery cost':
      'የተከፈለው ከዕቃው ዋጋ ይበልጣል',
  'Add this to the shelves?':
      'ይህ ወደ መደርደሪያ ይጨመር?',
  'Not yet':
      'ገና ነው',
  'Add it':
      'ይጨመር',
  'No connection. A delivery changes stock and cost together, so it cannot wait in the outbox — what you typed is still here.':
      'ኢንተርኔት የለም። ገቢ ዕቃ ለመመዝገብ ኢንተርኔት ያስፈልጋል። የጻፉት አልጠፋም።',
  'Receiving needs a connection':
      'ዕቃ ለመቀበል ኢንተርኔት ያስፈልጋል',
  'A delivery changes stock and cost together, so it cannot wait in the outbox the way a sale can.':
      'ገቢ ዕቃ ለመመዝገብ ኢንተርኔት ያስፈልጋል።',
  'No branch to receive at':
      'ዕቃ የሚቀበሉበት ቅርንጫፍ የለም',
  'You are not assigned to a branch that holds stock.':
      'ክምችት ወዳለው ቅርንጫፍ አልተመደቡም።',
  'Where it arrived':
      'የገባበት ቦታ',
  'What arrived?':
      'ምን ገባ?',
  'It goes onto this delivery':
      'በዚህ ገቢ ዕቃ ላይ ይጨመራል',
  'Search above and tap each product on the delivery note.':
      'ከላይ ይፈልጉና በማስረከቢያው ላይ ያለውን እያንዳንዱን ዕቃ ይንኩ።',
  'Who it came from':
      'ከማን እንደመጣ',
  'Not recorded':
      'አልተመዘገበም',
  'A new supplier…':
      'አዲስ አቅራቢ…',
  'Paid now':
      'አሁን የተከፈለ',
  'More than the delivery cost.':
      'ከዕቃው ዋጋ ይበልጣል።',
  'Paid by':
      'የተከፈለበት መንገድ',
  'Leave it empty if you paid for all of it.':
      'ሁሉንም ከከፈሉ ባዶ ይተዉት።',
  'Pay the rest by':
      'ቀሪውን የሚከፍሉበት ቀን',
  'Delivery cost':
      'የዕቃው ዋጋ',
  'Add to the shelves':
      'ወደ መደርደሪያ ይጨምሩ',
  'Remove':
      'ያስወግዱ',
  'How many':
      'ስንት',
  'Cost each':
      'የአንዱ ዋጋ',
  'No date agreed':
      'ቀን አልተወሰነም',
  'At {branch}':
      '{branch} ላይ',
  '{amount} still to pay':
      '{amount} ገና የሚከፈል',
  'at {amount} each':
      'እያንዳንዱ በ{amount}',
  '{quantity} {unit} of {product} added.':
      '{quantity} {unit} {product} ተጨምሯል።',
  '{quantity} {unit} of {product} added · {number}.':
      '{quantity} {unit} {product} ተጨምሯል · {number}።',
  '{count} products added.':
      '{count} ዕቃዎች ተጨምረዋል።',
  '{count} products added · {number}.':
      '{count} ዕቃዎች ተጨምረዋል · {number}።',
  '{amount} still to pay the supplier.':
      'ለአቅራቢው ገና {amount} ይከፈላል።',
  'Paid in full.':
      'ሙሉ በሙሉ ተከፍሏል።',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_count_screen.dart
  // ------------------------------------------------------------------ //
  'Keep counting':
      'መቁጠር ይቀጥሉ',
  'Save the count':
      'ቆጠራውን ያስቀምጡ',
  'No connection. Counting needs one — your typing is still here.':
      'ኢንተርኔት የለም። ቆጠራ ኢንተርኔት ያስፈልገዋል — የጻፉት ግን እዚሁ አለ።',
  'Count stock':
      'ክምችት ይቁጠሩ',
  'Branch':
      'ቅርንጫፍ',
  'Find a product':
      'ዕቃ ይፈልጉ',
  'Type what you count':
      'የቆጠሩትን ይጻፉ',
  'Counting needs a connection':
      'ቆጠራ ኢንተርኔት ያስፈልገዋል',
  'The count is written straight to the ledger, so it cannot wait in the outbox. Try again when you are back online.':
      'ቆጠራ ለመመዝገብ ኢንተርኔት ያስፈልጋል። ኢንተርኔት ሲመጣ እንደገና ይሞክሩ።',
  'No products to count':
      'የሚቆጠር ዕቃ የለም',
  'Add products to your catalogue first.':
      'መጀመሪያ ዕቃዎችን ወደ ዝርዝርዎ ይጨምሩ።',
  'Try part of the product name.':
      'የዕቃውን ስም ከፊል ይሞክሩ።',
  'Same as the record':
      'ከመዝገቡ ጋር አንድ ነው',
  'One quantity to change':
      'አንድ ብዛት ይቀየራል',
  '{count} quantities to change':
      '{count} ብዛቶች ይቀየራሉ',
  'At {branch}. The difference goes on the ledger; nothing already there is removed.':
      '{branch} ላይ። ልዩነቱ ብቻ ይመዘገባል።',
  'Recorded {products} at {branch}.':
      '{branch} ላይ {products} ተመዝግቧል።',
  'Save 1 quantity':
      '1 ብዛት ያስቀምጡ',
  'Save {count} quantities':
      '{count} ብዛቶች ያስቀምጡ',
  'Nothing recorded here yet · {total} to count':
      'እዚህ እስካሁን ምንም አልተመዘገበም · {total} የሚቆጠሩ',
  '{total} products on this shelf list':
      'በዚህ ዝርዝር ላይ {total} ዕቃዎች',
  'All {total} written down':
      'ሁሉም {total} ተጽፈዋል',
  '{written} of {total} written down':
      'ከ{total} {written} ተጽፈዋል',
  '{branch} — nothing recorded':
      '{branch} — ምንም አልተመዘገበም',
  'On record: {quantity} {unit}':
      'በመዝገቡ፦ {quantity} {unit}',
  '{change} {unit} on {quantity}':
      'በ{quantity} ላይ {change} {unit}',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_adjust_screen.dart
  // ------------------------------------------------------------------ //
  'No connection. This goes straight on the ledger, so it cannot wait in the outbox.':
      'ኢንተርኔት የለም። ይህን ለማድረግ ኢንተርኔት ያስፈልጋል።',
  'This needs a connection':
      'ይህ ኢንተርኔት ያስፈልገዋል',
  'A write-off goes straight on the ledger, so it cannot wait in the outbox.':
      'ኪሳራ ለመመዝገብ ኢንተርኔት ያስፈልጋል።',
  'No branch to change':
      'የሚቀየር ቅርንጫፍ የለም',
  'Where':
      'የት',
  'Which product?':
      'የትኛው ዕቃ?',
  'Anything to add':
      'የሚጨመር ነገር',
  'optional — dropped the crate, say':
      'ግዴታ አይደለም — ለምሳሌ ሳጥኑ ወደቀ',
  'Choose a product':
      'ዕቃ ይምረጡ',
  'Type how many':
      'ብዛቱን ይጻፉ',
  'That is more than is there':
      'ይህ ካለው ይበልጣል',
  'It is still here, but nobody can sell it.':
      'አሁንም እዚህ አለ፤ ግን ሊሸጥ አይችልም።',
  'It should be on the shelf and it is not.':
      'መደርደሪያው ላይ መኖር ነበረበት፤ ግን የለም።',
  'Found more':
      'ተጨማሪ ተገኘ',
  'There is more here than the books say.':
      'መዝገቡ ከሚለው በላይ እዚህ አለ።',
  '{quantity} {unit} of {product} taken off the books.':
      '{quantity} {unit} {product} እንደ ኪሳራ ተመዝግቧል።',
  'On record here: {quantity} {unit}':
      'እዚህ በመዝገቡ፦ {quantity} {unit}',
  'Only {quantity} {unit} on record here.':
      'እዚህ ያለው {quantity} {unit} ብቻ ነው።',
  'Take {quantity} {unit} off the books':
      '{quantity} {unit} እንደ ኪሳራ ይመዝገብ',
  'Add {quantity} {unit}':
      '{quantity} {unit} ይጨምሩ',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_transfers_screen.dart
  // ------------------------------------------------------------------ //
  'Transfers':
      'ዝውውሮች',
  'Transfers need a connection':
      'ዝውውሮች ኢንተርኔት ያስፈልጋቸዋል',
  'Asking for stock and answering a request both go straight to the ledger, so neither can wait in the outbox.':
      'ክምችት ለመጠየቅም ጥያቄ ለመመለስም ኢንተርኔት ያስፈልጋል።',
  'Allowing it does not move anything yet — the branch that asked still has to take it up.':
      'መፍቀድ ገና ምንም አያንቀሳቅስም — የጠየቀው ቅርንጫፍ መቀበል አለበት።',
  'Taking it up moves the stock now: it leaves the other branch and arrives at yours.':
      'መቀበል ክምችቱን አሁኑኑ ያንቀሳቅሳል፦ ከሌላው ቅርንጫፍ ወጥቶ የእርስዎ ቅርንጫፍ ይደርሳል።',
  'It has already left the other branch. Say so when it arrives, and it goes on your shelves.':
      'ከሌላው ቅርንጫፍ ወጥቷል። ሲደርስ ይመዝግቡ፤ ወደ መደርደሪያዎ ይገባል።',
  'Everything between branches':
      'በቅርንጫፎች መካከል ያለው ሁሉ',
  'Nothing between branches yet':
      'እስካሁን በቅርንጫፎች መካከል ምንም የለም',
  'Ask another branch for stock when you run short, and it will all be recorded here.':
      'ክምችት ሲያጥርዎ ሌላ ቅርንጫፍ ይጠይቁ፤ ሁሉም እዚህ ይመዘገባል።',
  'Send stock':
      'ክምችት ይላኩ',
  'Ask for stock':
      'ክምችት ይጠይቁ',
  'Note for the branch that asked (optional)':
      'ለጠየቀው ቅርንጫፍ ማስታወሻ (ግዴታ አይደለም)',
  'Allow it':
      'ይፈቀድ',
  'Allow':
      'ይፍቀዱ',
  'Say why — they will read it':
      'ምክንያቱን ይጻፉ — ያነቡታል',
  'Turn it down':
      'ውድቅ ይሁን',
  'Turn down':
      'ውድቅ ያድርጉ',
  'Take it':
      'ይቀበሉ',
  'No longer need it?':
      'ከአሁን በኋላ አያስፈልግዎትም?',
  'Why (optional)':
      'ለምን (ግዴታ አይደለም)',
  'Cancel the request':
      'ጥያቄውን ይሰርዙ',
  'Not any more':
      'ከአሁን በኋላ አያስፈልግም',
  'It arrived':
      'ደርሷል',
  'Did all of it arrive?':
      'ሁሉም ደርሷል?',
  'Bring it across?':
      'ይምጣ?',
  'Waiting for you ({count})':
      'እርስዎን የሚጠብቁ ({count})',
  'Yours to take up ({count})':
      'እርስዎ የሚቀበሏቸው ({count})',
  'On its way to you ({count})':
      'ወደ እርስዎ በመምጣት ላይ ({count})',
  'Allow {reference}?':
      '{reference} ይፈቀድ?',
  'Turn down {reference}?':
      '{reference} ውድቅ ይሁን?',
  'goes on the shelves at {branch} now. If some of it is missing, say it arrived and then count the shelf.':
      'አሁን {branch} ላይ ወደ መደርደሪያ ይገባል። ከፊሉ ከጎደለ፣ እንደደረሰ ይመዝግቡና ከዚያ መደርደሪያውን ይቁጠሩ።',
  'your branch':
      'የእርስዎ ቅርንጫፍ',
  'leaves {from} and arrives at {to} now.':
      'አሁን ከ{from} ወጥቶ {to} ላይ ይደርሳል።',
  'the other branch':
      'ሌላው ቅርንጫፍ',
  'yours':
      'የእርስዎ ቅርንጫፍ',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_request_screen.dart
  // ------------------------------------------------------------------ //
  'No connection. A request has to reach the other branch, so it cannot wait in the outbox.':
      'ኢንተርኔት የለም። ጥያቄ ለመላክ ኢንተርኔት ያስፈልጋል።',
  'Asking needs a connection':
      'መጠየቅ ኢንተርኔት ያስፈልገዋል',
  'A request has to reach the branch you are asking, so it cannot wait in the outbox.':
      'ጥያቄ ለመላክ ኢንተርኔት ያስፈልጋል።',
  'Only one branch':
      'አንድ ቅርንጫፍ ብቻ',
  'Sending needs two branches you work at. Ask the other branch for stock instead.':
      'ለመላክ የሚሰሩባቸው ሁለት ቅርንጫፎች ያስፈልጋሉ። በምትኩ ሌላውን ቅርንጫፍ ክምችት ይጠይቁ።',
  'A request needs another branch to ask. Add one under Settings on the web first.':
      'ጥያቄ የሚጠየቅ ሌላ ቅርንጫፍ ያስፈልገዋል። መጀመሪያ በድረ-ገጹ ላይ በቅንብሮች ውስጥ ይጨምሩ።',
  'From':
      'ከየት',
  'Where it is leaving':
      'የሚወጣበት',
  'The branch you are asking':
      'የሚጠይቁት ቅርንጫፍ',
  'To':
      'ወደየት',
  'Where it is going':
      'የሚሄድበት',
  'Where you need it':
      'የሚፈልጉበት',
  'Search above and tap a product to add it.':
      'ከላይ ይፈልጉና ለመጨመር ዕቃውን ይንኩ።',
  'Why you need it':
      'ለምን እንደሚፈልጉት',
  'optional — for whoever unloads it':
      'ግዴታ አይደለም — ለሚያወርደው ሰው',
  'e.g. sold out before lunch':
      'ለምሳሌ፦ ከምሳ በፊት አልቋል',
  'Sending…':
      'በመላክ ላይ…',
  'Add a product first':
      'መጀመሪያ ዕቃ ይጨምሩ',
  'Send it now':
      'አሁን ይላኩት',
  'Send the request':
      'ጥያቄውን ይላኩ',
  'Nothing moves until it is allowed and you take it up.':
      'እስኪፈቀድና እስኪቀበሉት ድረስ ምንም አይንቀሳቀስም።',
  'Only {quantity} {unit} at {branch}':
      '{branch} ላይ ያለው {quantity} {unit} ብቻ ነው',
  '{branch} has {quantity} {unit}':
      '{branch} ላይ {quantity} {unit} አለ',
  'You have {quantity} {unit} here':
      'እዚህ {quantity} {unit} አለዎት',
  'It leaves {from} now, and goes on the shelves at {to} when somebody there says it arrived.':
      'አሁን ከ{from} ይወጣል። {to} ያለ ሰው ሲቀበለው መደርደሪያ ላይ ይገባል።',

  // ------------------------------------------------------------------ //
  // lib/screens/product_form_screen.dart
  // ------------------------------------------------------------------ //
  'No connection. A product is not kept on the phone until the server has it, so this has to wait until you are back online.':
      'ኢንተርኔት የለም። አዲስ ዕቃ ለመጨመር ኢንተርኔት ያስፈልጋል።',
  'Give it a name first':
      'መጀመሪያ ስም ይስጡት',
  'Say what it is sold by':
      'በምን እንደሚሸጥ ይጻፉ',
  'Name the new kind':
      'የአዲሱን ዓይነት ስም ይጻፉ',
  'Check the numbers':
      'ቁጥሮቹን ያረጋግጡ',
  'Add it without a price':
      'ያለ ዋጋ ይጨምሩት',
  'What is it called?':
      'ስሙ ማን ነው?',
  'Berbere 1kg, say':
      'ለምሳሌ፦ በርበሬ 1 ኪ.ግ',
  'Sold by the':
      'የሚሸጥበት መለኪያ',
  'something else':
      'ሌላ',
  'What is it sold by?':
      'በምን ይሸጣል?',
  'dozen, roll, metre':
      'ደርዘን፣ ጥቅል፣ ሜትር',
  'Sells for':
      'የመሸጫ ዋጋ',
  'It costs you':
      'የእርስዎ ወጪ',
  'Each kind of this product has its own price. Change them from the product page.':
      'የዚህ ዕቃ እያንዳንዱ ዓይነት የራሱ ዋጋ አለው። ከዕቃው ገጽ ይቀይሯቸው።',
  'How many do you have now?':
      'አሁን ስንት አለዎት?',
  'Leave it empty to count them later':
      'በኋላ ለመቁጠር ባዶ ይተዉት',
  'At':
      'ቅርንጫፍ',
  'What kind of thing is it?':
      'ምን ዓይነት ነገር ነው?',
  'optional — it groups the shelves':
      'ግዴታ አይደለም — መደርደሪያዎቹን ይመድባል',
  'Not grouped':
      'ያልተመደበ',
  'A new kind…':
      'አዲስ ዓይነት…',
  'Name the kind':
      'የምድቡ ስም',
  'Spices, say':
      'ለምሳሌ፦ ቅመማ ቅመም',
  'Warn me when it is down to':
      'እዚህ ሲደርስ ያስጠንቅቁኝ',
  'It shows as running low from there':
      'ከዚያ ጀምሮ እያለቀ እንደሆነ ይታያል',
  'Barcode':
      'ባርኮድ',
  'the number under the stripes, if it has one':
      'ካለው፣ ከመስመሮቹ ስር ያለው ቁጥር',
  'Your own code for it':
      'የራስዎ መለያ ኮድ',
  'Show it in your online shop':
      'በኦንላይን ሱቅዎ ላይ ያሳዩት',
  'No connection. The price is as it was; try again when you are back online.':
      'ኢንተርኔት የለም። ዋጋው እንደነበረ ነው፤ ኢንተርኔት ሲመለስ እንደገና ይሞክሩ።',
  'That is less than it costs you: you lose {amount} on each {unit}.':
      'ይህ ከወጪው ያነሰ ነው፦ በእያንዳንዱ {unit} {amount} ይከስራሉ።',
  'You make {amount} on each {unit}.':
      'በእያንዳንዱ {unit} {amount} ያተርፋሉ።',
  'Add it · {quantity} {unit} here':
      'ይጨምሩት · እዚህ {quantity} {unit}',
  'A new product':
      'አዲስ ዕቃ',
  'for one {unit}':
      'ለአንድ {unit}',
  '{name} now sells for {price}.':
      '{name} አሁን በ{price} ይሸጣል።',
  'for one {unit} · no price until now':
      'ለአንድ {unit} · እስካሁን ዋጋ አልነበረውም',
  'for one {unit} · was {price}':
      'ለአንድ {unit} · ቀድሞ {price}',

  // ------------------------------------------------------------------ //
  // lib/screens/product_form_screen.dart
  // ------------------------------------------------------------------ //
  'Added {name}.|product':
      '{name} ተጨምሯል።',

  // ------------------------------------------------------------------ //
  // lib/screens/shop_screen.dart
  // ------------------------------------------------------------------ //
  'Link copied. Paste it wherever your customers are.':
      'ሊንኩ ተቀድቷል። ደንበኞችዎ ባሉበት ይለጥፉት።',
  'Close your online shop?':
      'የኦንላይን ሱቅዎ ይዘጋ?',
  'Customers will not be able to see it or order from it until you open it again. Orders you already have stay as they are.':
      'እንደገና እስኪከፍቱት ድረስ ደንበኞች ሊያዩትም ሆነ ሊያዝዙበት አይችሉም። ያሉዎት ትዕዛዞች እንዳሉ ይቆያሉ።',
  'Keep it open':
      'ክፍት ይሁን',
  'Close it':
      'ይዘጋ',
  'Your shop is open. Customers can see it now.':
      'ሱቅዎ ክፍት ነው። ደንበኞች አሁን ሊያዩት ይችላሉ።',
  'Your shop is closed.':
      'ሱቅዎ ተዘግቷል።',
  'No connection, so the shop is as it was.':
      'ኢንተርኔት የለም፤ ስለዚህ ሱቁ እንደነበረ ነው።',
  'Marked as answered.':
      'እንደተመለሰ ተመዝግቧል።',
  'No connection — it is still open.':
      'ኢንተርኔት የለም — አሁንም ክፍት ነው።',
  'Not available for your role':
      'ለእርስዎ ሚና አይገኝም',
  'Ask an owner or manager if you need access to the online shop.':
      'የኦንላይን ሱቁን ማግኘት ከፈለጉ ባለቤቱን ወይም ሥራ አስኪያጁን ይጠይቁ።',
  'The shop needs a connection':
      'ሱቁ ኢንተርኔት ያስፈልገዋል',
  'Orders and questions from customers are kept on the server. Pull down to try again once you are back online.':
      'ትዕዛዞችንና ጥያቄዎችን ለማየት ኢንተርኔት ያስፈልጋል። ኢንተርኔት ሲመጣ ወደ ታች ይጎትቱ።',
  'The shop could not be opened':
      'ሱቁን መክፈት አልተቻለም',
  'No connection. This is the shop as it was when last loaded.':
      'ኢንተርኔት የለም። ይህ ለመጨረሻ ጊዜ ሲጫን የነበረው ሱቅ ነው።',
  'No orders yet. When a customer orders from your online shop, it shows here and this tab gets a red number.':
      'እስካሁን ትዕዛዝ የለም። ደንበኛ ከኦንላይን ሱቅዎ ሲያዝዝ እዚህ ይታያል፤ ይህ ትርም ቀይ ቁጥር ያገኛል።',
  'Nothing is waiting for you. Every order is answered.':
      'እርስዎን የሚጠብቅ ነገር የለም። ሁሉም ትዕዛዝ መልስ አግኝቷል።',
  'Hide':
      'ይደብቁ',
  'Show':
      'ያሳዩ',
  'Customers cannot see your shop or order from it.':
      'ደንበኞች ሱቅዎን ሊያዩትም ሆነ ሊያዝዙበት አይችሉም።',
  'Open, but nothing is on show yet. Choose which products customers see from the web.':
      'ክፍት ነው፤ ግን ገና የሚታይ ዕቃ የለም። ደንበኞች የሚያዩትን ዕቃ ከድረ-ገጹ ይምረጡ።',
  'Copy the link':
      'ሊንኩን ይቅዱ',
  'See it as a customer':
      'እንደ ደንበኛ ይመልከቱት',
  'Open to customers':
      'ለደንበኞች ክፍት',
  'A customer':
      'ደንበኛ',
  'Asked about':
      'የጠየቁት',
  'A question holds no stock. Call them back with a price; if they want it, sell it at the till.':
      'ጥያቄ ክምችት አይይዝም። ዋጋ ይዘው መልሰው ይደውሉላቸው፤ ከፈለጉት በሽያጭ ገጹ ይሽጡት።',
  'I have answered it':
      'መልሼዋለሁ',
  'Waiting for the customer ({count})':
      'ደንበኛውን የሚጠብቁ ({count})',
  'Earlier orders ({count})':
      'የቀደሙ ትዕዛዞች ({count})',
  'Questions from customers ({count})':
      'የደንበኞች ጥያቄዎች ({count})',
  'open':
      'ክፍት',
  'closed':
      'ዝግ',
  '{products} on show to customers.':
      'ለደንበኞች {products} ይታያሉ።',
  'Asked about {products}':
      'ስለ {products} ጠይቀዋል',
  'Deliver to {place}':
      '{place} ይድረስ',
  'a product':
      'አንድ ዕቃ',
  'new':
      'አዲስ',
  'seen':
      'ታይቷል',
  'priced':
      'ዋጋ ተሰጥቷል',
  'answered':
      'ተመልሷል',

  // ------------------------------------------------------------------ //
  // lib/screens/shop_order_screen.dart
  // ------------------------------------------------------------------ //
  'The customer says they have paid. Check your account, then say whether the money arrived.':
      'ደንበኛው እንደከፈሉ ይናገራሉ። ሂሳብዎን አይተው ገንዘቡ መድረሱን ይመዝግቡ።',
  'Paid — the money arrived. Turn it into a sale when the goods go out.':
      'ተከፍሏል — ገንዘቡ ደርሷል። ዕቃዎቹ ሲወጡ ወደ ሽያጭ ይቀይሩት።',
  'A new order. Check the prices, then send it to the customer.':
      'አዲስ ትዕዛዝ። ዋጋዎቹን አይተው ለደንበኛው ይላኩት።',
  'Not sent yet. Send it when the prices are right.':
      'ገና አልተላከም። ዋጋዎቹ ሲስተካከሉ ይላኩት።',
  'Sent. Waiting for the customer to say yes or pay.':
      'ተልኳል። ደንበኛው እስኪቀበሉ ወይም እስኪከፍሉ በመጠበቅ ላይ።',
  'The customer said yes. Turn it into a sale when they pay or collect.':
      'ደንበኛው ተቀብለዋል። ሲከፍሉ ወይም ሲወስዱ ወደ ሽያጭ ይቀይሩት።',
  'The customer said no.':
      'ደንበኛው አልተቀበሉም።',
  'It ran out before the customer answered. Send it again to give them more time.':
      'ደንበኛው መልስ ከመስጠታቸው በፊት ጊዜው አልፏል። ተጨማሪ ጊዜ ለመስጠት እንደገና ይላኩት።',
  'Sold. The goods are off the shelf and it is in your sales.':
      'ተሽጧል። ዕቃዎቹ ከመደርደሪያ ወጥተዋል፤ በሽያጮችዎ ውስጥም ገብቷል።',
  'Turned down.':
      'ውድቅ ተደርጓል።',
  'No connection. An order is never kept on the phone, so this has to wait until you are back online.':
      'ኢንተርኔት የለም። ትዕዛዝ በስልኩ ላይ ፈጽሞ አይቀመጥም፤ ስለዚህ ኢንተርኔት እስኪመለስ መጠበቅ አለበት።',
  'Sent. The customer can see your prices now.':
      'ተልኳል። ደንበኛው አሁን ዋጋዎችዎን ማየት ይችላሉ።',
  'Turn this order down?':
      'ይህ ትዕዛዝ ውድቅ ይሁን?',
  'The customer will see that it is no longer on offer. This cannot be undone.':
      'ደንበኛው ከአሁን በኋላ እንደማይቀርብ ያያሉ። ይህ መቀልበስ አይቻልም።',
  'Why (optional) — out of stock, say':
      'ለምን (ግዴታ አይደለም) — ለምሳሌ ክምችት አልቋል',
  'Changed. The customer sees the new figures on their link.':
      'ተቀይሯል። ደንበኛው አዲሶቹን ቁጥሮች በሊንካቸው ያያሉ።',
  'Changed. The customer sees nothing until you send it.':
      'ተቀይሯል። እስኪልኩት ድረስ ደንበኛው ምንም አያዩም።',
  'Sold — one thing to know':
      'ተሽጧል — ማወቅ ያለብዎት አንድ ነገር',
  'OK':
      'እሺ',
  'the money':
      'ገንዘቡን',
  'Their order page will say it arrived.':
      'የትዕዛዝ ገጻቸው እንደደረሰ ያሳያል።',
  'Yes':
      'አዎ',
  'The money did not arrive?':
      'ገንዘቡ አልደረሰም?',
  'Their order page will say it was not found, with anything you write here.':
      'የትዕዛዝ ገጻቸው እዚህ ከሚጽፉት ጋር እንዳልተገኘ ያሳያል።',
  'What to tell them (optional)':
      'የሚነግሯቸው (ግዴታ አይደለም)',
  'Marked as arrived. Turn the order into a sale to put it in your books.':
      'እንደደረሰ ተመዝግቧል። አሁን ትዕዛዙን ወደ ሽያጭ ይቀይሩ።',
  'Marked as not found.':
      'እንዳልተገኘ ተመዝግቧል።',
  'This slip is a document, not a picture. Open it on the web to read it.':
      'ይህ ደረሰኝ ሰነድ እንጂ ምስል አይደለም። ለማንበብ በድረ-ገጹ ላይ ይክፈቱት።',
  'This picture could not be shown. Open it on the web.':
      'ይህ ምስል ሊታይ አልቻለም። በድረ-ገጹ ላይ ይክፈቱት።',
  'Close':
      'ይዝጉ',
  'No connection. The slip is not kept on the phone.':
      'ኢንተርኔት የለም። ደረሰኙ በስልኩ ላይ አይቀመጥም።',
  'Link copied. Paste it to the customer.':
      'ሊንኩ ተቀድቷል። ለደንበኛው ይለጥፉት።',
  'Order':
      'ትዕዛዝ',
  'Orders need a connection':
      'ትዕዛዞች ኢንተርኔት ያስፈልጋቸዋል',
  'An order is never kept on the phone, so it is never shown — or answered — out of date.':
      'ትዕዛዝ በስልኩ ላይ ፈጽሞ አይቀመጥም፤ ስለዚህ ያረጀ መረጃ አይታይም — መልስም አይሰጥበትም።',
  'This order is no longer there.':
      'ይህ ትዕዛዝ ከአሁን በኋላ የለም።',
  'It came through the marketplace, so other shops were asked too. A quick, fair price wins it.':
      'በገበያ ቦታው በኩል ስለመጣ ሌሎች ሱቆችም ተጠይቀዋል። ፈጣንና ፍትሃዊ ዋጋ ያሸንፋል።',
  'Call':
      'ይደውሉ',
  'Tap a line to change it. The customer sees the new figures straight away.':
      'ለመቀየር መስመሩን ይንኩ። ደንበኛው አዲሶቹን አሃዞች ወዲያውኑ ያያሉ።',
  'Tap a line to change its price or how many.':
      'ዋጋውን ወይም ብዛቱን ለመቀየር መስመሩን ይንኩ።',
  'Proof of payment':
      'የክፍያ ማረጋገጫ',
  'Copy the customer’s link':
      'የደንበኛውን ሊንክ ይቅዱ',
  'Give every item a price first':
      'መጀመሪያ ለእያንዳንዱ ዕቃ ዋጋ ይስጡ',
  'Confirm the prices and send':
      'ዋጋዎቹን አረጋግጠው ይላኩ',
  'Sell it':
      'ይሽጡት',
  'Turn it into a sale':
      'ወደ ሽያጭ ይቀይሩት',
  'Send it again':
      'እንደገና ይላኩት',
  'See the sale':
      'ሽያጩን ይመልከቱ',
  'Amount not given':
      'መጠኑ አልተገለጸም',
  'See the slip':
      'ደረሰኙን ይመልከቱ',
  'Line':
      'ዕቃ',
  'Price each':
      'የአንዱ ዋጋ',
  'Give it a price and how many.':
      'ዋጋና ብዛት ይስጡት።',
  'Sold from':
      'የተሸጠበት',
  'More than the goods':
      'ከዕቃዎቹ ዋጋ ይበልጣል',
  'That is more than the goods':
      'ይህ ከዕቃዎቹ ዋጋ ይበልጣል',
  'Needs the full amount':
      'ሙሉው መጠን ያስፈልጋል',
  'says paid':
      'ከፍለናል ይላሉ',
  'not sent':
      'አልተላከም',
  'waiting':
      'በመጠበቅ ላይ',
  'said yes':
      'ተቀብለዋል',
  'said no':
      'አልተቀበሉም',
  'ran out':
      'ጊዜው አልፏል',
  'sold':
      'ተሸጧል',
  'turned down':
      'ውድቅ ተደርጓል',
  'Sold.':
      'ተሽጧል።',
  'Sold · {number}.':
      'ተሽጧል · {number}።',
  'You found {amount} in your account?':
      '{amount} በሂሳብዎ ውስጥ አገኙ?',
  'ref {reference}':
      'ቁጥር {reference}',
  'Delivery|fee':
      'የማድረሻ ክፍያ',
  'The price ran out on {date}.':
      'ዋጋው {date} ላይ ጊዜው አልፏል።',
  'The price holds until {date}.':
      'ዋጋው እስከ {date} ይቆያል።',
  '{quantity} wanted · no price yet':
      '{quantity} ተፈልጓል · ገና ዋጋ የለውም',
  'to check':
      'የሚረጋገጥ',
  'arrived':
      'ደርሷል',
  'not found':
      'አልተገኘም',
  'from {name}':
      'ከ{name}',
  'paid {date}':
      '{date} የተከፈለ',
  'You said: {note}':
      'እርስዎ ያሉት፦ {note}',
  'The goods come off the shelf now: {amount}.':
      'ዕቃዎቹ አሁን ከመደርደሪያ ይወጣሉ፦ {amount}።',
  'Delivery ({amount}) is not part of the sale. Collect it separately.':
      'የማድረሻ ክፍያው ({amount}) የሽያጩ አካል አይደለም። ለብቻው ይቀበሉት።',
  'The goods only come to {amount}.':
      'የዕቃዎቹ ዋጋ {amount} ብቻ ነው።',
  'You are not allowed to sell on credit, so the whole {amount} has to be paid first.':
      'በዱቤ ለመሸጥ አልተፈቀደልዎትም፤ ስለዚህ ሙሉው {amount} አስቀድሞ መከፈል አለበት።',
  '{amount} stays owing, on this customer’s credit.':
      '{amount} በዚህ ደንበኛ ዱቤ ላይ ዕዳ ሆኖ ይቆያል።',
  'Sell it · {amount} on credit':
      'ይሽጡት · {amount} በዱቤ',
  'Sell it · paid in full':
      'ይሽጡት · ሙሉ በሙሉ ተከፍሏል',

  // ------------------------------------------------------------------ //
  // lib/core/api_client.dart
  // ------------------------------------------------------------------ //
  'The server took too long to answer.':
      'መልሱ በጣም ዘገየ። እንደገና ይሞክሩ።',
  'No connection.':
      'ኢንተርኔት የለም።',
  'No connection. Your work is saved and will sync when you are back online.':
      'ኢንተርኔት የለም። ስራዎ ተቀምጧል፤ ኢንተርኔት ሲመለስ ይላካል።',
  'Request failed ({status})':
      'ጥያቄው አልተሳካም ({status})',

  // ------------------------------------------------------------------ //
  // lib/core/app_state.dart
  // ------------------------------------------------------------------ //
  'Your session expired. Please sign in again.':
      'የመግቢያ ጊዜዎ አብቅቷል። እባክዎ እንደገና ይግቡ።',

  // ------------------------------------------------------------------ //
  // lib/main.dart
  // ------------------------------------------------------------------ //
  'Online shop':
      'ኦንላይን ሱቅ',

  // ------------------------------------------------------------------ //
  // lib/widgets/offline_banner.dart
  // ------------------------------------------------------------------ //
  'item|queued':
      'መዝገብ',

  // ------------------------------------------------------------------ //
  // lib/screens/more_screen.dart
  // ------------------------------------------------------------------ //
  'salesperson':
      'ሻጭ',
  'stock user':
      'ዕቃ ጠባቂ',

  // ------------------------------------------------------------------ //
  // lib/screens/sale_screen.dart
  // ------------------------------------------------------------------ //
  'No product called “{typed}”.':
      '“{typed}” የሚባል ዕቃ አልተገኘም።',
  'There is nothing to sell yet. Add what you sell under Stock first.':
      'ገና የሚሸጥ ዕቃ የለም። መጀመሪያ በ«ክምችት» ውስጥ የሚሸጡትን ይጨምሩ።',

  // ------------------------------------------------------------------ //
  // lib/screens/stock_screen.dart
  // ------------------------------------------------------------------ //
  'Add the first thing you sell, and it appears here.':
      'የሚሸጡትን የመጀመሪያ ዕቃ ይጨምሩ፤ እዚህ ይታያል።',
  'Add your first product':
      'የመጀመሪያ ዕቃዎን ይጨምሩ',

  // ------------------------------------------------------------------ //
  // lib/screens/sign_in_screen.dart, register_screen.dart, join_screen.dart
  // ------------------------------------------------------------------ //
  'Phone number or email':
      'ስልክ ቁጥር ወይም ኢሜይል',
  'Type your phone number or email':
      'ስልክ ቁጥርዎን ወይም ኢሜይልዎን ይጻፉ',
  'Forgot your password?':
      'የይለፍ ቃልዎን ረሱ?',
  'I have a code':
      'ኮድ አለኝ',
  'Open a new shop':
      'አዲስ ሱቅ ይክፈቱ',
  'Open the shop':
      'ሱቁን ይክፈቱ',
  'Opening a shop needs a connection.':
      'ሱቅ ለመክፈት ኢንተርኔት ያስፈልጋል።',
  'It takes a minute.': 'አንድ ደቂቃ ብቻ ይወስዳል።',
  'It takes a minute. Try it free for {count} months.':
      'አንድ ደቂቃ ብቻ ይወስዳል። ለ{count} ወር በነጻ ይሞክሩት።',
  'It takes a minute. Try it free for {count} days.':
      'አንድ ደቂቃ ብቻ ይወስዳል። ለ{count} ቀናት በነጻ ይሞክሩት።',
  'Name of the shop':
      'የሱቁ ስም',
  'Abebe General Store, say':
      'ለምሳሌ፦ አበበ ሸቀጣሸቀጥ',
  'Type the name of the shop':
      'የሱቁን ስም ይጻፉ',
  'Your name':
      'ስምዎ',
  'Type your name':
      'ስምዎን ይጻፉ',
  'Type the whole phone number, like 0911 22 33 44':
      'ሙሉውን ስልክ ቁጥር ይጻፉ፣ ለምሳሌ 0911 22 33 44',
  'Choose a password':
      'የይለፍ ቃል ይምረጡ',
  'At least 8 letters or numbers':
      'ቢያንስ 8 ፊደል ወይም ቁጥር',
  'Use at least 8 letters or numbers':
      'ቢያንስ 8 ፊደል ወይም ቁጥር ይጠቀሙ',
  'Email (optional)':
      'ኢሜይል (ካለዎት)',
  'Only if you have one':
      'ካለዎት ብቻ',
  'Using a code needs a connection.':
      'ኮድ ለመጠቀም ኢንተርኔት ያስፈልጋል።',
  'Type your phone number and the 6-digit code the shop owner gave you. It works for a new worker, and for a forgotten password.':
      'ስልክ ቁጥርዎን እና የሱቁ ባለቤት የሰጠዎትን ባለ 6 አሃዝ ኮድ ይጻፉ። ለአዲስ ሰራተኛም፣ የይለፍ ቃሉን ለረሳም ያገለግላል።',
  'Your phone number':
      'ስልክ ቁጥርዎ',
  'The code':
      'ኮዱ',
  'The code has 6 digits':
      'ኮዱ 6 አሃዝ ነው',
  'Only if you are new':
      'አዲስ ከሆኑ ብቻ',
  'Choose one of at least 8 letters or numbers. If you already have a password, type that one.':
      'ቢያንስ 8 ፊደል ወይም ቁጥር ያለው ይምረጡ። የይለፍ ቃል ቀድሞ ካለዎት እሱኑ ይጻፉ።',
  'Continue':
      'ይቀጥሉ',

  // ------------------------------------------------------------------ //
  // lib/screens/team_screen.dart, more_screen.dart
  // ------------------------------------------------------------------ //
  'Staff':
      'ሰራተኞች',
  'Add a worker, or give a code for a forgotten password':
      'ሰራተኛ ይጨምሩ፣ ወይም የይለፍ ቃል ለረሳ ኮድ ይስጡ',
  'Staff needs a connection':
      'የሰራተኞች ዝርዝር ኢንተርኔት ያስፈልገዋል',
  'Add a worker with their phone number. You get a 6-digit code to give them; they type it into Suqe on their phone.':
      'ሰራተኛን በስልክ ቁጥራቸው ይጨምሩ። ባለ 6 አሃዝ ኮድ ያገኛሉ፤ ኮዱን ይስጧቸው፣ እነሱም በስልካቸው ሱቄ ውስጥ ይጽፉታል።',
  'Add a worker':
      'ሰራተኛ ይጨምሩ',
  'People who work here':
      'እዚህ የሚሰሩ ሰዎች',
  'not joined yet':
      'ገና አልገቡም',
  'turned off':
      'ታግዷል',
  'They have not joined yet.':
      'ገና አልገቡም።',
  'If they forgot their password, give them a new code.':
      'የይለፍ ቃላቸውን ከረሱ፣ አዲስ ኮድ ይስጧቸው።',
  'Show the code again':
      'ኮዱን እንደገና ያሳዩ',
  'Give a new code':
      'አዲስ ኮድ ይስጡ',
  'Giving a code needs a connection.':
      'ኮድ ለመስጠት ኢንተርኔት ያስፈልጋል።',
  'Give {name} this code':
      'ይህን ኮድ ለ{name} ይስጡ',
  'On their phone they open Suqe, tap “I have a code”, and type their phone number and this code. It works for 7 days.':
      'በስልካቸው ሱቄን ከፍተው «ኮድ አለኝ» ይነካሉ። ስልክ ቁጥራቸውንና ይህን ኮድ ይጽፋሉ። ለ7 ቀን ያገለግላል።',
  'They open Suqe, tap “I have a code”, type their phone number and this code, and choose a new password. It works until tomorrow.':
      'ሱቄን ከፍተው «ኮድ አለኝ» ይነካሉ። ስልክ ቁጥራቸውንና ይህን ኮድ ይጽፋሉ። አዲስ የይለፍ ቃል ይመርጣሉ። እስከ ነገ ያገለግላል።',
  'Suqe code for {shop}: {code}. Open Suqe, tap “I have a code”, then type your phone number and this code.':
      'የ{shop} ሱቄ ኮድ፦ {code}። ሱቄን ከፍተው «ኮድ አለኝ» ይንኩ። ስልክ ቁጥርዎንና ይህን ኮድ ይጻፉ።',
  'Copy the message':
      'መልዕክቱን ይቅዱ',
  'Copied. Paste it into a message to send it.':
      'ተቀድቷል። ለመላክ በመልዕክት ውስጥ ይለጥፉት።',
  'Type their name':
      'ስማቸውን ይጻፉ',
  'Their phone number':
      'ስልክ ቁጥራቸው',
  'What they do':
      'ስራቸው',
  'Every branch':
      'ሁሉም ቅርንጫፎች',
  'Choose at least one branch':
      'ቢያንስ አንድ ቅርንጫፍ ይምረጡ',
  'Adding a worker needs a connection.':
      'ሰራተኛ ለመጨመር ኢንተርኔት ያስፈልጋል።',
  'Add, and get the code':
      'ይጨምሩ፣ ኮዱንም ያግኙ',
  'Owner':
      'ባለቤት',
  'Salesperson':
      'ሻጭ',
  'Stock keeper':
      'ዕቃ ጠባቂ',
  'Manager':
      'ስራ አስኪያጅ',
  'Sells and looks after customers. Does not see costs or profit.':
      'ይሸጣሉ፣ ደንበኞችን ያስተናግዳሉ። የግዢ ዋጋንና ትርፍን አያዩም።',
  'Receives deliveries, counts and moves stock. Does not sell.':
      'የሚመጣ ዕቃ ይቀበላሉ፣ ዕቃ ይቆጥራሉ፣ ያዘዋውራሉ። አይሸጡም።',
  'Runs the shop day to day, and sees the reports.':
      'የሱቁን የዕለት ስራ ይመራሉ፣ ሪፖርቶችንም ያያሉ።',

  // ------------------------------------------------------------------ //
  // lib/core/calendar.dart, lib/screens/more_screen.dart: the calendar
  // ------------------------------------------------------------------ //
  'morning|clock':
      'ጠዋት',
  'midday|clock':
      'ቀን',
  'afternoon|clock':
      'ከሰዓት',
  'evening|clock':
      'ማታ',
  'night|clock':
      'ሌሊት',
  'Calendar':
      'የቀን አቆጣጠር',
  'Choose a calendar':
      'የቀን አቆጣጠር ይምረጡ',
  'Ethiopian':
      'የኢትዮጵያ',
  'Gregorian':
      'የፈረንጅ (ግሪጎሪያን)',

  // ------------------------------------------------------------------ //
  // lib/screens/business_screen.dart: the shop's details and rules
  // ------------------------------------------------------------------ //
  'Shop details':
      'የሱቅ መረጃ',
  'Name, phone, TIN and rules':
      'ስም፣ ስልክ፣ TIN እና ደንቦች',
  'Only the owner can change these.':
      'እነዚህን መቀየር የሚችለው ባለቤቱ ብቻ ነው።',
  'Address':
      'አድራሻ',
  'TIN':
      'የግብር ከፋይ ቁጥር (TIN)',
  'Printed on receipts':
      'በደረሰኝ ላይ ይታተማል',
  'What you sell':
      'የሚሸጡት ዓይነት',
  'Clothes, phones, groceries…':
      'ልብስ፣ ስልክ፣ ሸቀጣሸቀጥ…',
  'Tax (%)':
      'ታክስ (%)',
  'Leave it empty if you charge no tax':
      'ታክስ ካላስከፈሉ ባዶ ይተዉት',
  'Type a number from 0 to 100':
      'ከ0 እስከ 100 ቁጥር ይጻፉ',
  'Remind staff, days before a due date':
      'ከመክፈያ ቀን ስንት ቀን በፊት ሰራተኞች ይታወሱ',
  'Type a number from 0 to 60':
      'ከ0 እስከ 60 ቁጥር ይጻፉ',
  'Rules':
      'ደንቦች',
  'A credit sale needs a customer':
      'የዱቤ ሽያጭ የደንበኛ ስም ይፈልጋል',
  'Without a name, nobody can be asked to pay.':
      'ስም ከሌለ ማንንም ክፍያ መጠየቅ አይቻልም።',
  'Hide sold-out items in the online shop':
      'ያለቁ ዕቃዎችን በኦንላይን ሱቁ ይደብቁ',
  'Connect to the internet, then try again.':
      'ኢንተርኔት ያገናኙ፣ ከዚያ እንደገና ይሞክሩ።',

  // ------------------------------------------------------------------ //
  // lib/screens/branches_screen.dart
  // ------------------------------------------------------------------ //
  'Branches':
      'ቅርንጫፎች',
  'Open, rename or close a branch':
      'ቅርንጫፍ ይክፈቱ፣ ስሙን ይቀይሩ ወይም ይዝጉ',
  'Add a branch':
      'ቅርንጫፍ ይጨምሩ',
  'Change the branch':
      'ቅርንጫፉን ይቀይሩ',
  'Name of the branch':
      'የቅርንጫፉ ስም',
  'Type the name of the branch':
      'የቅርንጫፉን ስም ይጻፉ',
  'Phone number (optional)':
      'ስልክ ቁጥር (ካለ)',
  'Address (optional)':
      'አድራሻ (ካለ)',
  'Open the branch':
      'ቅርንጫፉን ይክፈቱ',
  'Open it again':
      'እንደገና ይክፈቱት',
  'Close this branch':
      'ይህን ቅርንጫፍ ይዝጉ',
  'Close {name}?':
      '{name} ይዘጋ?',
  'Nobody can sell there until it opens again.':
      'እንደገና እስኪከፈት ድረስ እዚያ መሸጥ አይቻልም።',
  '{name} is open':
      '{name} ተከፍቷል',
  'Every product is there, with none in stock. Count what is on its shelves.':
      'ሁሉም ዕቃ እዚያ አለ፣ ብዛቱ ግን 0 ነው። በመደርደሪያው ያለውን ይቁጠሩ።',
  'Count now':
      'አሁን ይቁጠሩ',
  'Later':
      'በኋላ',
  'main|branch':
      'ዋና',
  'closed|branch':
      'ተዘግቷል',

  // ------------------------------------------------------------------ //
  // lib/screens/pricing_screen.dart
  // ------------------------------------------------------------------ //
  'Price rule':
      'የዋጋ ደንብ',
  'How much to add to the cost':
      'በግዢ ዋጋ ላይ ምን ያህል እንደሚጨመር',
  'Suqe suggests selling prices with this rule. You can still change any price.':
      'ሱቄ በዚህ ደንብ የመሸጫ ዋጋ ይጠቁማል። ማንኛውንም ዋጋ መቀየር ይችላሉ።',
  'Add a share of the cost':
      'በግዢ ዋጋው ላይ ይጨምሩ',
  'Cost 100, add 25%: sells for 125':
      'ግዢ 100፣ 25% ይጨመራል፦ በ125 ይሸጣል',
  'Keep a share of the price':
      'ከመሸጫ ዋጋው ትርፍ ያስቀሩ',
  'Cost 100, keep 25%: sells for 133.33':
      'ግዢ 100፣ 25% ትርፍ ይቀራል፦ በ133.33 ይሸጣል',
  'Percent':
      'መቶኛ',
  'Round prices to':
      'ዋጋውን ያጠጋጉ',
  'No rounding':
      'አይጠጋጋ',
  'Bought for {cost}: sells for {price}':
      'በ{cost} የተገዛ፣ በ{price} ይሸጣል',
  'Type a number, like 25':
      'ቁጥር ይጻፉ፤ ለምሳሌ 25',
  'Type a number below 100':
      'ከ100 በታች ቁጥር ይጻፉ',
  '{count} products or kinds have a rule of their own.':
      '{count} ዕቃዎች ወይም ዓይነቶች የራሳቸው ደንብ አላቸው።',

  // ------------------------------------------------------------------ //
  // lib/screens/reports_screen.dart
  // ------------------------------------------------------------------ //
  'Reports':
      'ሪፖርቶች',
  'Sales, profit, stock and money owed':
      'ሽያጭ፣ ትርፍ፣ ክምችት እና ዱቤ',
  'Yesterday':
      'ትናንት',
  'Last 7 days':
      'ያለፉት 7 ቀናት',
  'Last 30 days':
      'ያለፉት 30 ቀናት',
  'This month':
      'ይህ ወር',
  'This year':
      'ይህ ዓመት',
  'Items sold':
      'የተሸጡ ዕቃዎች',
  'Profit':
      'ትርፍ',
  'after what the goods cost':
      'የዕቃው ግዢ ከተቀነሰ በኋላ',
  'Discounts given: {amount}':
      'የተሰጠ ቅናሽ፦ {amount}',
  'Came back: {amount}':
      'የተመለሰ፦ {amount}',
  'How they paid':
      'እንዴት እንደከፈሉ',
  'Day by day':
      'በየቀኑ',
  'Sold the most':
      'በብዛት የተሸጡ',
  '{count} sold':
      '{count} ተሽጧል',
  'Stock now':
      'ያለው ክምችት',
  'Worth, at cost':
      'ዋጋው በግዢ ዋጋ',
  'Worth, at selling price':
      'ዋጋው በመሸጫ ዋጋ',
  'Running low':
      'እያለቀ ያለ',
  'tap to see them':
      'ለማየት ይንኩ',
  'Customers owe':
      'ደንበኞች ያለባቸው',
  'Late':
      'ጊዜው ያለፈ',
  'Due in 7 days: {amount}':
      'በ7 ቀን የሚደርስ፦ {amount}',

  // ------------------------------------------------------------------ //
  // lib/screens/subscription_screen.dart
  // ------------------------------------------------------------------ //
  'Subscription':
      'የሱቄ ክፍያ',
  'Your plan, bills and what is owed':
      'ጥቅልዎ፣ ሂሳቦች እና ቀሪ ክፍያ',
  'Your Suqe plan':
      'የሱቄ ጥቅልዎ',
  'On trial':
      'በሙከራ ላይ',
  'Active':
      'እየሰራ',
  'View only':
      'ለማየት ብቻ',
  'Stopped':
      'ቆሟል',
  'The trial ends {date}':
      'ሙከራው {date} ያልቃል',
  'day left':
      'ቀን ቀርቷል',
  'days left':
      'ቀን ቀርቷል',
  'Paid until {date}':
      'እስከ {date} ተከፍሏል',
  'To pay: {amount}':
      'የሚከፈል፦ {amount}',
  'What your plan allows':
      'ጥቅልዎ የሚፈቅደው',
  'Products':
      'ዕቃዎች',
  '{used} of {allowed}':
      '{used} ከ{allowed}',
  '{used} · no limit':
      '{used} · ገደብ የለም',
  'Bills':
      'ሂሳቦች',
  'Paid|bill':
      'ተከፍሏል',
  'Part paid':
      'በከፊል ተከፍሏል',
  'Not paid yet':
      'ገና አልተከፈለም',
  'Late|bill':
      'ጊዜው አልፏል',
  'Cancelled|bill':
      'ተሰርዟል',

  // ------------------------------------------------------------------ //
  // lib/screens/more_screen.dart: running the shop
  // ------------------------------------------------------------------ //
  'Running the shop':
      'ሱቁን ማስተዳደር',

  // ------------------------------------------------------------------ //
  // lib/screens/product_form_screen.dart: the product's other name
  // ------------------------------------------------------------------ //
  'Other name (optional)':
      'ሌላ ስም (ካለ)',
  'በርበሬ 1 ኪሎ, say':
      'ለምሳሌ፦ Berbere 1kg',
  'In the other language. Search finds either name.':
      'በሌላው ቋንቋ። ፍለጋው በሁለቱም ስም ያገኘዋል።',

  // ------------------------------------------------------------------ //
  // lib/widgets/common.dart: help for ideas that need explaining
  // ------------------------------------------------------------------ //
  'What is this?':
      'ይህ ምንድን ነው?',
  'Got it':
      'ገባኝ',
  'This is the most a customer may owe you.':
      'ደንበኛው ሊያለብዎት የሚችለው ከፍተኛ ገንዘብ ይህ ነው።',
  'When a sale goes past it, your rule decides.':
      'ሽያጭ ከዚያ ሲያልፍ፣ የመረጡት ደንብ ይወስናል።',
  'It can warn you, ask a manager, or stop the sale.':
      'ሊያስጠነቅቅዎ፣ ስራ አስኪያጅ ሊያስፈቅድ ወይም ሽያጩን ሊያቆም ይችላል።',
  'Taking goods off as a loss':
      'ዕቃን እንደ ኪሳራ መቀነስ',
  'Use this for goods that broke, spoiled or went missing.':
      'ለተሰበረ፣ ለተበላሸ ወይም ለጠፋ ዕቃ ይጠቀሙበት።',
  'They come out of stock as a loss.':
      'ዕቃዎቹ እንደ ኪሳራ ከክምችት ይቀነሳሉ።',
  'Write the reason, so the loss can be checked later.':
      'በኋላ እንዲታይ ምክንያቱን ይጻፉ።',
  'The customer sends a photo of their bank or Telebirr receipt.':
      'ደንበኛው የባንክ ወይም የቴሌብር ደረሰኙን ፎቶ ይልካል።',
  'First check the money arrived in your account.':
      'መጀመሪያ ገንዘቡ ሂሳብዎ ውስጥ መግባቱን ያረጋግጡ።',
  'Then accept it, and the order can be sold.':
      'ከዚያ ይቀበሉት፤ ትዕዛዙም ወደ ሽያጭ ይቀየራል።',
  'Prices for the customer':
      'ለደንበኛው የሚላክ ዋጋ',
  'You send the customer the price of what they asked for.':
      'ደንበኛው ለጠየቀው ዕቃ ዋጋውን ይልካሉ።',
  'It is not a sale yet, and stock does not move.':
      'ገና ሽያጭ አይደለም፤ ክምችቱም አይቀንስም።',
  'When they pay or agree, turn it into a sale.':
      'ሲከፍሉ ወይም ሲስማሙ ወደ ሽያጭ ይቀይሩት።',
  // Getting started, kinds of goods and the walk-in customer.
  'Getting started':
      'ለመጀመር',
  '{done} of {total} done':
      'ከ{total} {done} ተጠናቋል',
  'Hidden. Find it again in More.':
      'ተደብቋል። በ«ተጨማሪ» ውስጥ መልሰው ያገኙታል።',
  'NEXT':
      'ቀጥሎ',
  'Add the goods you sell':
      'የሚሸጡትን ዕቃ ያስገቡ',
  'Then you can sell them and see how many are left.':
      'ከዚያ መሸጥ፣ ስንት እንደቀረም ማየት ይችላሉ።',
  'Add a product':
      'ዕቃ ይጨምሩ',
  'Add your customers':
      'ደንበኞችዎን ይጨምሩ',
  'Save the people who buy on credit, to know who owes you.':
      'ማን ዕዳ እንዳለበት ለማወቅ፣ በዱቤ የሚገዙትን ያስገቡ።',
  'Make your first sale':
      'የመጀመሪያ ሽያጭዎን ያድርጉ',
  'Each sale takes goods off your stock and counts the money.':
      'እያንዳንዱ ሽያጭ ዕቃውን ከክምችቱ ይቀንሳል፣ ገንዘቡንም ይቆጥራል።',
  'Start selling':
      'መሸጥ ይጀምሩ',
  'Add your workers':
      'ሰራተኞችዎን ይጨምሩ',
  'Each worker signs in on their own phone. You see who sold what.':
      'እያንዳንዱ ሰራተኛ በራሱ ስልክ ይገባል። ማን ምን እንደሸጠ ያያሉ።',
  'Add your shop\'s phone and address':
      'የሱቅዎን ስልክና አድራሻ ያስገቡ',
  'They go on your receipts, so customers can find you.':
      'ደንበኞች እንዲያገኙዎት በደረሰኝዎ ላይ ይታተማሉ።',
  'Add them':
      'ያስገቡ',
  'I work alone':
      'ብቻዬን እሠራለሁ',
  'Not now':
      'አሁን አይደለም',
  'Your shop is ready':
      'ሱቅዎ ዝግጁ ነው',
  'Every step is done. Well done!':
      'ሁሉም ተጠናቋል። እንኳን ደስ አለዎት!',
  'Skipped':
      'ታልፏል',
  'Show it on Home':
      'በ«መነሻ» ላይ ይታይ',
  'What to do first, step by step':
      'መጀመሪያ የሚሠሩት፣ በየደረጃው',
  'Your shop is open!':
      'ሱቅዎ ተከፍቷል!',
  'We made a few things to start with:':
      'ለመጀመር እነዚህን አዘጋጅተንልዎታል፦',
  '{count} kinds of goods, like {examples}. Change them any time.':
      '{count} የዕቃ ዓይነቶች፣ ለምሳሌ {examples}። በፈለጉ ጊዜ ይቀይሯቸው።',
  '{name}, for people who buy and go.':
      '{name}፣ ገዝተው ለሚሄዱ ሰዎች።',
  'Next, add the goods you sell. The list on Home shows each step.':
      'ቀጥሎ የሚሸጡትን ዕቃ ያስገቡ። በ«መነሻ» ያለው ዝርዝር ደረጃዎቹን ያሳያል።',
  'The list on Home shows what to do next.':
      'በ«መነሻ» ያለው ዝርዝር ቀጥሎ ምን እንደሚሠሩ ያሳያል።',
  'Kinds of goods':
      'የዕቃ ዓይነቶች',
  'Groups for your goods, like drinks or clothes':
      'ዕቃዎችዎን በዓይነት ይለዩ፣ ለምሳሌ መጠጥ ወይም ልብስ',
  'Changing the kinds needs a connection.':
      'ዓይነቶችን ለመቀየር ኢንተርኔት ያስፈልጋል።',
  'Add a kind':
      'ዓይነት ይጨምሩ',
  '{name} added.':
      '{name} ተጨምሯል።',
  'Rename':
      'ስሙን ይቀይሩ',
  'Now called {name}.':
      'አሁን ስሙ {name} ነው።',
  'Remove {name}?':
      '{name} ይወገድ?',
  'No product is in it.':
      'ምንም ዕቃ የለበትም።',
  '{products} are in it. They stay, with no kind.':
      'በውስጡ {products} አለ። ዕቃዎቹ ይቀራሉ፤ ዓይነት አይኖራቸውም።',
  '{name} removed.':
      '{name} ተወግዷል።',
  'Kinds put your goods in groups, so they are easy to find.':
      'ዕቃዎችዎን በዓይነት ሲለዩ በቀላሉ ይገኛሉ።',
  'No kinds yet':
      'ገና ዓይነት የለም',
  'Add one, like Drinks or Clothes.':
      'አንድ ይጨምሩ፣ ለምሳሌ መጠጦች ወይም ልብስ።',
  'No products yet':
      'ገና ዕቃ የለም',
  'Tap a kind to change its name.':
      'ስሙን ለመቀየር ዓይነቱን ይንኩ።',
  'Name of the kind':
      'የዓይነቱ ስም',
  'Change the kinds':
      'ዓይነቶቹን ይቀይሩ',
  'A kind groups your goods, like drinks or clothes.':
      'ዓይነት ዕቃዎችዎን ይለያል፣ ለምሳሌ መጠጦች ወይም ልብስ።',
  'Then the stock list can show one kind at a time.':
      'ከዚያ የክምችት ዝርዝሩ አንድ ዓይነት ብቻ ማሳየት ይችላል።',
  'Rename them, remove them, or add your own.':
      'ስማቸውን ይቀይሩ፣ ያስወግዱ፣ ወይም የራስዎን ይጨምሩ።',
  'The walk-in customer':
      'አላፊ ደንበኛ',
  'It stands for people who buy and go.':
      'ገዝተው ለሚሄዱ ሰዎች የሚያገለግል ነው።',
  'When you choose nobody at the till, the sale goes here.':
      'ሲሸጡ ማንንም ካልመረጡ፣ ሽያጩ እዚህ ይገባል።',
  'It cannot buy on credit: credit needs a name and phone.':
      'በዱቤ አይገዛም፤ ዱቤ ስምና ስልክ ይፈልጋል።',
  'For people who buy and go':
      'ገዝተው ለሚሄዱ ሰዎች',
  'The till uses this customer when you choose nobody.':
      'ሲሸጡ ማንንም ካልመረጡ ሽያጩ በዚህ ደንበኛ ይያዛል።',
  'It cannot buy on credit.':
      'በዱቤ አይገዛም።',
  'A walk-in customer cannot buy on credit. Choose who is buying.':
      'አላፊ ደንበኛ በዱቤ አይገዛም። የሚገዛውን ሰው ይምረጡ።',
  // Who made a sale.
  'Sold by {name}':
      'የሸጠው፦ {name}',
  // The app's own name.
  'Suqe':
      'ሱቄ',
  // Preparing a proforma on the phone.
  'New proforma':
      'አዲስ ፕሮፎርማ',
  'A price offer for a customer. It is not a sale, and stock does not move.':
      'ለደንበኛ የሚሰጥ የዋጋ ዝርዝር ነው። ሽያጭ አይደለም፤ ክምችትም አይቀንስም።',
  'For whom?':
      'ለማን ነው?',
  'Choose the customer':
      'ደንበኛውን ይምረጡ',
  'What do they want?':
      'ምን ይፈልጋሉ?',
  'Search for a product':
      'ዕቃ ይፈልጉ',
  'No product has that name.':
      'በዚህ ስም ዕቃ የለም።',
  'Tap a line to change how many.':
      'ብዛቱን ለመቀየር መስመሩን ይንኩ።',
  'Prepare the proforma':
      'ፕሮፎርማውን ያዘጋጁ',
  'Preparing…':
      'እየተዘጋጀ ነው…',
  'A proforma needs a connection. Try again when you are back online.':
      'ፕሮፎርማ ኢንተርኔት ያስፈልገዋል። ኢንተርኔት ሲመለስ እንደገና ይሞክሩ።',
  // Packs and what is weighed: a carton of 24, 1.5 kg of sugar.
  'Single pieces':
      'በነጠላ',
  '{price} for one {unit}':
      'አንድ {unit} {price}',
  'By amount':
      'በመጠን',
  'By money':
      'በብር',
  'For how much money?':
      'በስንት ብር?',
  'How much?':
      'ምን ያህል?',
  'Give each pack a name':
      'ለእያንዳንዱ ጥቅል ስም ይስጡ',
  'Say how many are in one {name}':
      'በአንድ {name} ውስጥ ስንት እንዳለ ይጻፉ',
  'Packs':
      'ጥቅሎች',
  'A carton or a sack of it, bought or sold whole.':
      'በሙሉ የሚገዛ ወይም የሚሸጥ ካርቶን ወይም ጆንያ።',
  'Pack name':
      'የጥቅሉ ስም',
  'How many in one?':
      'በአንዱ ውስጥ ስንት?',
  'Price of one':
      'የአንዱ መሸጫ ዋጋ',
  'Barcode of the pack':
      'የጥቅሉ ባርኮድ',
  'Add a pack':
      'ጥቅል ይጨምሩ',
  'Cost of one {pack}':
      'የአንድ {pack} ዋጋ',
  'Get the new Suqe':
      'አዲሱን ሱቄ ያውርዱ',
  'This version of Suqe can no longer be used. Get the new one, then open Suqe again.':
      'ይህ የሱቄ መተግበሪያ ያረጀ ነው። አዲሱን አውርደው ሱቄን እንደገና ይክፈቱ።',
  '{count} waiting on this phone. They are sent once the new one is in.':
      'በዚህ ስልክ ላይ {count} ይጠብቃል። አዲሱ ሲገባ ይላካል።',
  'Install the new one over this one. Do not delete this one first.':
      'አዲሱን በዚህ ላይ ይጫኑ። ይህን መጀመሪያ አያጥፉት።',
  'Ask Suqe support for the new one.':
      'አዲሱን ከሱቄ ድጋፍ ይጠይቁ።',
  'Check again':
      'እንደገና ያረጋግጡ',
  'This version: {version}':
      'ይህ መተግበሪያ፦ {version}',
  'A new version of Suqe is ready':
      'አዲስ የሱቄ መተግበሪያ ደርሷል',
  'Get it when you have a moment.':
      'ጊዜ ሲያገኙ ያውርዱት።',
  'Get the new Suqe to finish sending this.':
      'ይህን ለመላክ አዲሱን ሱቄ ያውርዱ።',
  'Most discount staff can give (%)':
      'ሠራተኞች ሊሰጡ የሚችሉት ከፍተኛ ቅናሽ (%)',
  'Managers can give more. Leave it empty for no limit.':
      'ሥራ አስኪያጅ ከዚህ በላይ መስጠት ይችላል። ገደብ ካልፈለጉ ባዶ ይተዉት።',
  'Logo':
      'ሎጎ',
  'Shown at the top of every proforma you send.':
      'በሚልኩት ፕሮፎርማ ሁሉ ላይ ከላይ ይታያል።',
  'Add logo':
      'ሎጎ ይጨምሩ',
  'Change logo':
      'ሎጎ ይቀይሩ',
  'Remove logo':
      'ሎጎውን ያንሱ',
  'How buyers contact you':
      'ገዢዎች እርስዎን የሚያገኙበት',
  'No phone number':
      'ስልክ ቁጥር የለም',
  'No Telegram yet':
      'ቴሌግራም ገና የለም',
  'Telegram @{name}':
      'ቴሌግራም @{name}',
  'Buyers call you on this number.':
      'ገዢዎች በዚህ ቁጥር ይደውሉልዎታል።',
  'Telegram username (optional)':
      'የቴሌግራም ስም (ግዴታ አይደለም)',
  'Set this so buyers can contact you on Telegram. It shows on your shop page and in their basket.':
      'ገዢዎች በቴሌግራም እንዲያገኙዎት ይህን ያስገቡ። በሱቅዎ ገጽና በገዢው ቅርጫት ላይ ይታያል።',
  'A Telegram username is 5 to 32 letters, numbers or _, and starts with a letter':
      'የቴሌግራም ስም ከ5 እስከ 32 ፊደል፣ ቁጥር ወይም _ ነው። በፊደል ይጀምራል።',
  'Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44':
      'የኢትዮ ቴሌኮም (09…) ወይም የሳፋሪኮም (07…) ሞባይል ቁጥር ያስገቡ። ለምሳሌ 0911 22 33 44',
  'Mobile number':
      'የሞባይል ቁጥር',
  'Ethio Telecom (09…) or Safaricom (07…). You sign in with it.':
      'ኢትዮ ቴሌኮም (09…) ወይም ሳፋሪኮም (07…)። በዚህ ቁጥር ይገባሉ።',
  'Check your phone':
      'ስልክዎን ይመልከቱ',
  'We sent a code by SMS to {phone}. It works for 10 minutes.':
      'ወደ {phone} ኮድ በኤስኤምኤስ ልከናል። ለ10 ደቂቃ ይሰራል።',
  'Code from the SMS':
      'በኤስኤምኤስ የመጣው ኮድ',
  'Confirm and open the shop':
      'አረጋግጠው ሱቁን ይክፈቱ',
  'Send the code again in {seconds} seconds':
      'በ{seconds} ሰከንድ ውስጥ እንደገና መላክ ይችላሉ',
  'Send the code again':
      'ኮዱን እንደገና ይላኩልኝ',
  'Change the number':
      'ቁጥሩን ይቀይሩ',
  'A new code is on its way.':
      'አዲስ ኮድ እየመጣ ነው።',
  'Checking the code needs a connection.':
      'ኮዱን ለማረጋገጥ ኢንተርኔት ያስፈልጋል።',
  'Selling from {branch}':
      'ከ{branch} እየሸጡ ነው',
  'Which branch are you selling from?':
      'ከየትኛው ቅርንጫፍ ነው የሚሸጡት?',
  "The goods come off that branch's shelf.":
      'ዕቃው ከዚያ ቅርንጫፍ መደርደሪያ ይወጣል።',
  'Main branch':
      'ዋና ቅርንጫፍ',
  // ------------------------------------------------------------------ //
  // Choosing a plan and paying for it: subscription_screen.dart, shell_screen.dart
  // ------------------------------------------------------------------ //
  'See your plan':
      'ጥቅልዎን ይዩ',
  'See the plans':
      'ጥቅሎቹን ይዩ',
  'Choose a plan':
      'ጥቅል ይምረጡ',
  '1 month':
      '1 ወር',
  '1 year':
      '1 ዓመት',
  '{count} months':
      '{count} ወር',
  '/ year':
      '/ በዓመት',
  '/ {count} months':
      '/ በ{count} ወር',
  'You save {amount}':
      '{amount} ይቆጥባሉ',
  'Paid by the month only':
      'በወር ብቻ ይከፈላል',
  'Choose this plan':
      'ይህን ጥቅል ይምረጡ',
  'Chosen':
      'ተመርጧል',
  'Most chosen':
      'ብዙዎች የመረጡት',
  'Your plan':
      'የእርስዎ ጥቅል',
  '/ month':
      '/ በወር',
  'Up to 1 branch':
      'እስከ 1 ቅርንጫፍ',
  'Up to {count} branches':
      'እስከ {count} ቅርንጫፍ',
  'Up to 1 staff account':
      'እስከ 1 ሠራተኛ',
  'Up to {count} staff accounts':
      'እስከ {count} ሠራተኛ',
  'Up to 1 product':
      'እስከ 1 ዕቃ',
  'Up to {count} products':
      'እስከ {count} ዕቃ',
  'You have more than this plan allows. You keep everything, but cannot add more.':
      'ይህ ጥቅል ከሚፈቅደው በላይ አለዎት። ሁሉም ይቆያል፤ ግን መጨመር አይችሉም።',
  "Only the shop's owner can pay for the plan.":
      'ለጥቅሉ መክፈል የሚችለው የሱቁ ባለቤት ብቻ ነው።',
  'Suqe will add them soon. Ask Suqe support meanwhile.':
      'ሱቄ በቅርቡ ያስገባቸዋል። እስከዚያ የሱቄን እገዛ ይጠይቁ።',
  'Pay {amount} for {plan}':
      'ለ{plan} {amount} ይክፈሉ',
  'Send the money to one of these':
      'ገንዘቡን ከእነዚህ ወደ አንዱ ይላኩ',
  'Suqe has not said where to pay yet. Ask Suqe support.':
      'ሱቄ የሚከፈልበትን ገና አላስገባም። የሱቄን እገዛ ይጠይቁ።',
  'Copy':
      'ይቅዱ',
  'Copied':
      'ተቀድቷል',
  'Send us the slip':
      'ደረሰኙን ይላኩልን',
  'A photo of the bank slip, or a screenshot from telebirr or the bank app.':
      'የባንክ ደረሰኝ ፎቶ፤ ወይም የቴሌብር ወይም የባንክ መተግበሪያ የስክሪን ፎቶ።',
  'Take a photo':
      'ፎቶ ያንሱ',
  'From your photos':
      'ከፎቶዎችዎ',
  'Transaction number':
      'የግብይት ቁጥር',
  'optional, from the slip':
      'ግዴታ አይደለም፤ ከደረሰኙ ላይ',
  'Send the slip':
      'ደረሰኙን ይላኩ',
  'Payment under review':
      'ክፍያዎ እየታየ ነው',
  'We are checking your slip for {plan}: {amount}.':
      'ለ{plan} የላኩትን ደረሰኝ እያየን ነው፦ {amount}።',
  'It usually takes less than a day. We will tell you when it is done.':
      'ብዙ ጊዜ ከአንድ ቀን አይበልጥም። ሲያልቅ እንነግርዎታለን።',
  'Sent {date}':
      '{date} ተልኳል',
  'We could not confirm your payment.':
      'ክፍያዎን ማረጋገጥ አልቻልንም።',
  'Choose your plan below and send the slip again.':
      'ከታች ጥቅልዎን ይምረጡ፤ ደረሰኙን እንደገና ይላኩ።',

  // ------------------------------------------------------------------ //
  // Purchases and expenses
  // ------------------------------------------------------------------ //
  'Rent':
      'ኪራይ',
  'Salaries and wages':
      'ደመወዝ',
  'Electricity and water':
      'መብራትና ውሃ',
  'Phone and internet':
      'ስልክና ኢንተርኔት',
  'Transport and loading':
      'ትራንስፖርትና ጫኝ',
  'Tea and food':
      'ሻይና ምግብ',
  'Taxes and fees':
      'ግብርና ክፍያዎች',
  'Repairs':
      'ጥገና',
  'Shop supplies (bags, cleaning)':
      'የሱቅ ዕቃዎች (ፌስታል፣ ጽዳት)',
  'Other|expense':
      'ሌላ',
  'expense':
      'ወጪ',
  'Expenses':
      'ወጪዎች',
  'Expense {number} saved: {amount} for {what}.':
      'ወጪ {number} ተቀምጧል፦ {amount} · {what}።',
  'Expenses need a connection':
      'ወጪዎች ኢንተርኔት ያስፈልጋቸዋል',
  'Connect to the internet, then pull down to try again.':
      'ኢንተርኔት ያገናኙ፤ ከዚያ ወደ ታች ጎትተው እንደገና ይሞክሩ።',
  'Every expense':
      'ሁሉም ወጪዎች',
  'What you wrote down':
      'እርስዎ የመዘገቡት',
  'Nothing spent in this period':
      'በዚህ ጊዜ ምንም ወጪ የለም',
  '{count} · {amount}, cancelled ones left out':
      '{count} · {amount}፤ የተሰረዙት አልተቆጠሩም',
  'Spent':
      'የወጣ',
  'Where the money went':
      'ገንዘቡ የት ሄደ',
  'Who spent it':
      'ማን አወጣው',
  'Someone who has left':
      'ሱቁን የለቀቀ ሰው',
  'Cancelled: {reason}':
      'ተሰርዟል፦ {reason}',
  'Cancelled':
      'ተሰርዟል',
  'Paid to {name}':
      'ለ{name} ተከፍሏል',
  'Written down by {name}':
      'የመዘገበው፦ {name}',
  'Cancelled by {name}: {reason}':
      'በ{name} ተሰርዟል፦ {reason}',
  'Cancel this expense':
      'ይህን ወጪ ይሰርዙ',
  'Why cancel {number}?':
      '{number} ለምን ይሰረዛል?',
  'It stays in the list, marked, and leaves the totals.':
      'በዝርዝሩ ላይ ምልክት ተደርጎበት ይቆያል። ከድምሩ ይወጣል።',
  'Reason':
      'ምክንያት',
  'Cancel it':
      'ይሰርዙት',
  '{number} is cancelled.':
      '{number} ተሰርዟል።',
  'No connection. Try again when you are online.':
      'ኢንተርኔት የለም። ሲገናኙ እንደገና ይሞክሩ።',
  'Mobile money':
      'የሞባይል ገንዘብ',
  'Card':
      'ካርድ',
  'Cheque':
      'ቼክ',
  'Other|payment':
      'ሌላ',
  'Add an expense':
      'ወጪ ይመዝግቡ',
  'Choose what the money was for':
      'ገንዘቡ ለምን እንደወጣ ይምረጡ',
  'Type how much was spent':
      'ምን ያህል እንደወጣ ይጻፉ',
  'Write what this expense was for':
      'ወጪው ለምን እንደሆነ ይጻፉ',
  'No connection. What you typed is still here — try again when you are online.':
      'ኢንተርኔት የለም። የጻፉት አልጠፋም — ሲገናኙ እንደገና ይሞክሩ።',
  'What was the money for?':
      'ገንዘቡ ለምን ወጣ?',
  'When?':
      'መቼ?',
  'Another day…':
      'ሌላ ቀን…',
  'Paid with':
      'የተከፈለበት',
  'Paid to (optional)':
      'ለማን ተከፈለ (ግዴታ አይደለም)',
  'the landlord, a porter…':
      'ለአከራዩ፣ ለጫኝ…',
  'What was it for?':
      'ለምን ነበር?',
  'Note (optional)':
      'ማስታወሻ (ግዴታ አይደለም)',
  'Save expense':
      'ወጪውን ያስቀምጡ',
  'Purchases':
      'ግዢዎች',
  'What you bought, each with its number':
      'የገዙት ዕቃ፣ እያንዳንዱ በቁጥሩ',
  'Rent, wages, transport: where the money goes.':
      'ኪራይ፣ ደመወዝ፣ ትራንስፖርት፦ ገንዘቡ የት እንደሚሄድ።',
  'New purchase':
      'አዲስ ግዢ',
  'What you bought, and what it cost':
      'የገዙትንና ዋጋውን ይመዝግቡ',
  'Purchase from {supplier}':
      'ከ{supplier} የተገዛ',
  'New purchase from them':
      'ከእነሱ አዲስ ግዢ',
  'You can record purchases, but not see their costs.':
      'ግዢ መመዝገብ ይችላሉ፤ ዋጋቸውን ግን ማየት አይችሉም።',
  'Ask the owner if you need to see past purchases.':
      'ያለፉ ግዢዎችን ማየት ከፈለጉ ባለቤቱን ይጠይቁ።',
  'Number, supplier or their invoice':
      'ቁጥር፣ አቅራቢ ወይም የአቅራቢው ደረሰኝ',
  'Purchases need a connection':
      'ግዢዎች ኢንተርኔት ያስፈልጋቸዋል',
  'No purchases yet':
      'እስካሁን ግዢ የለም',
  'Record what you buy from suppliers. The stock goes up as you save.':
      'ከአቅራቢ የሚገዙትን ይመዝግቡ። ሲያስቀምጡ ክምችቱ ይጨምራል።',
  'Try the number, or part of the supplier\'s name.':
      'ቁጥሩን ወይም የአቅራቢውን ስም ከፊል ይሞክሩ።',
  'The newest {count} of {total}. Search to find an older one.':
      'ከ{total} ውስጥ አዲሶቹ {count}። የቆየውን ለማግኘት ይፈልጉ።',
  'No supplier':
      'አቅራቢ የለም',
  'Their invoice: {number}':
      'የአቅራቢው ደረሰኝ፦ {number}',
  'Still owed':
      'ያልተከፈለ',
  'What you bought':
      'የገዙት ዕቃ',
  'Transport and other costs: {amount}, shared across the products.':
      'ትራንስፖርትና ሌሎች ወጪዎች፦ {amount}። በዕቃዎቹ ላይ ተከፋፍሏል።',
  'Profit after expenses':
      'ከወጪ በኋላ ያለ ትርፍ',

  // ------------------------------------------------------------------ //
  // A new password by SMS, help, the privacy policy and terms, deleting
  // an account, and the tax line on a receipt
  // ------------------------------------------------------------------ //
  'A new password needs a connection.':
      'አዲስ የይለፍ ቃል ለመምረጥ ኢንተርኔት ያስፈልጋል።',
  'Your password has been changed. Sign in with the new one.':
      'የይለፍ ቃልዎ ተቀይሯል። በአዲሱ ይግቡ።',
  'Call Suqe support to choose a new password.':
      'አዲስ የይለፍ ቃል ለመምረጥ ለሱቄ ድጋፍ ይደውሉ።',
  'Work in a shop? The owner can also give you a code.':
      'በሱቅ ውስጥ ይሰራሉ? ባለቤቱም ኮድ ሊሰጥዎት ይችላል።',
  'Type your phone number. We will send a code by SMS.':
      'ስልክ ቁጥርዎን ይጻፉ። ኮድ በኤስኤምኤስ እንልካለን።',
  'Send the code':
      'ኮዱን ይላኩልኝ',
  'New password':
      'አዲስ የይለፍ ቃል',
  'Save the new password':
      'አዲሱን የይለፍ ቃል ያስቀምጡ',
  'No SMS after a minute? Check the number, or call support.':
      'ከአንድ ደቂቃ በኋላ መልዕክት አልመጣም? ቁጥሩን ያረጋግጡ፣ ወይም ለድጋፍ ይደውሉ።',
  'Need help? Call Suqe support:':
      'እገዛ ይፈልጋሉ? ለሱቄ ድጋፍ ይደውሉ፦',
  'Call Suqe support:':
      'ለሱቄ ድጋፍ ይደውሉ፦',
  'Help':
      'እገዛ',
  'How to use Suqe':
      'የአጠቃቀም መመሪያ',
  'Step by step, with pictures':
      'በየደረጃው፣ ከምስሎች ጋር',
  'Read more in the guide':
      'በመመሪያው ተጨማሪ ያንብቡ',
  'Privacy policy':
      'የግል መረጃ ፖሊሲ',
  'Terms of use':
      'የአጠቃቀም ደንቦች',
  'By opening a shop, you agree to these:':
      'ሱቅ ሲከፍቱ በእነዚህ ይስማማሉ፦',
  'This is not a tax receipt.':
      'ይህ የግብር ደረሰኝ አይደለም።',
  'Delete your account':
      'መለያዎን ይሰርዙ',
  'Deleting the account needs a connection.':
      'መለያውን ለመሰረዝ ኢንተርኔት ያስፈልጋል።',
  'Your account is deleted':
      'መለያዎ ተሰርዟል',
  'You can no longer sign in. Thank you for using Suqe.':
      'ከአሁን በኋላ መግባት አይችሉም። ሱቄን ስለተጠቀሙ እናመሰግናለን።',
  'Your shop will be deleted':
      'ሱቅዎ ይሰረዛል',
  '{shop} and all its records will be deleted on {date}.':
      '{shop} እና መዝገቦቹ ሁሉ {date} ይሰረዛሉ።',
  'Changed your mind? Tap “Keep the shop” at the top of the screen before that day.':
      'ሐሳብዎን ቀየሩ? ከዚያ ቀን በፊት ከገጹ ላይ «ሱቁ ይቆይ»ን ይንኩ።',
  'You are the only owner of {shops}.':
      'የ{shops} ብቸኛ ባለቤት እርስዎ ነዎት።',
  'The shop and all its records will be deleted {days} days after you confirm.':
      'ካረጋገጡ ከ{days} ቀን በኋላ ሱቁ እና መዝገቦቹ ሁሉ ይሰረዛሉ።',
  'Its online shop closes at once. Until the day, you can keep the shop.':
      'የኦንላይን ሱቁ ወዲያውኑ ይዘጋል። እስከዚያ ቀን ድረስ ሱቁን ማስቀረት ይችላሉ።',
  'Take a copy first: on the web, Reports and Credit can download your records.':
      'መጀመሪያ ቅጂ ይውሰዱ፤ በድረ-ገጹ «ሪፖርቶች» እና «ዱቤ» መዝገቦችዎን ያወርዳሉ።',
  'Your account is deleted at once.':
      'መለያዎ ወዲያውኑ ይሰረዛል።',
  'You leave every shop and can no longer sign in.':
      'ከሁሉም ሱቆች ይወጣሉ፤ ከዚያ በኋላ መግባት አይችሉም።',
  'Your name stays on the sales you made. They are the shop\'s records.':
      'ስምዎ ባደረጓቸው ሽያጮች ላይ ይቀራል። እነሱ የሱቁ መዝገቦች ናቸው።',
  'Your password':
      'የይለፍ ቃልዎ',
  'To prove it is you':
      'እርስዎ መሆንዎን ለማረጋገጥ',
  'I understand my shop will be deleted':
      'ሱቁ እንደሚሰረዝ ተረድቻለሁ',
  'I understand this cannot be undone':
      'ይህ መመለስ እንደማይችል ተረድቻለሁ',
  'Delete my account':
      'መለያዬን ይሰርዙልኝ',
  'This shop will be deleted on {date}.':
      'ይህ ሱቅ {date} ይሰረዛል።',
  'Keep the shop':
      'ሱቁ ይቆይ',
  'The shop will not be deleted. Open the online shop again from Shop.':
      'ሱቁ አይሰረዝም። የኦንላይን ሱቁን ከ«ሱቅ» እንደገና ይክፈቱ።',
  'Keeping the shop needs a connection.':
      'ሱቁን ለማስቀረት ኢንተርኔት ያስፈልጋል።',

  // Paying two ways at the till
  'Another way to pay':
      'ሌላ የመክፈያ መንገድ',
  'Amount':
      'መጠን',
  'Remove this payment':
      'ይህን ክፍያ ያስወግዱ',
  'Split the payment':
      'ክፍያውን ይከፋፍሉ',
  'Change can only be given from cash. Lower the other amounts.':
      'መልስ የሚሰጠው ከጥሬ ገንዘብ ብቻ ነው። ሌሎቹን መጠኖች ይቀንሱ።',

  // A shared phone: whose queued sale it is, and where it belongs
  'Waiting for {name} to sign in on this phone.':
      '{name} በዚህ ስልክ እስኪገቡ ይጠብቃል።',
  'Made by {name}':
      'የመዘገቡት፦ {name}',
  'Made in {shop}. It is sent when someone from that shop signs in.':
      'የተመዘገበው በ{shop} ነው። ከዚያ ሱቅ ሰው ሲገባ ይላካል።',

  // A product's photo, taken on the phone
  'No photo yet':
      'ገና ፎቶ የለም',
  'Photo':
      'ፎቶ',
  'Photo saved. Buyers see it in your online shop.':
      'ፎቶው ተቀምጧል። ገዢዎች በኦንላይን ሱቅዎ ያዩታል።',
  'Adding a photo needs a connection.':
      'ፎቶ ለማከል ኢንተርኔት ያስፈልጋል።',
  'Removing a photo needs a connection.':
      'ፎቶ ለማስወገድ ኢንተርኔት ያስፈልጋል።',
  'Remove the photo?':
      'ፎቶው ይወገድ?',
  'Buyers will no longer see it in your online shop.':
      'ገዢዎች በኦንላይን ሱቅዎ ከእንግዲህ አያዩትም።',

  // End of the day: the money, and counting the drawer
  'End of day':
      'የቀኑ መዝጊያ',
  'The day\'s money, and counting the drawer':
      'የቀኑ ገንዘብ እና የመሳቢያ ቆጠራ',
  'Money by each way of paying':
      'ገንዘብ በየመክፈያው መንገድ',
  'Taken at the till':
      'በሽያጭ የገባ',
  'Debts paid back':
      'የተከፈለ ዱቤ',
  'Given back':
      'የተመለሰ ገንዘብ',
  'Paid to suppliers':
      'ለአቅራቢ የተከፈለ',
  'Nothing came in or went out.':
      'ምንም አልገባም፣ አልወጣምም።',
  'Choose a branch to count its drawer.':
      'መሳቢያውን ለመቁጠር ቅርንጫፍ ይምረጡ።',
  'The drawer at {branch}':
      'የ{branch} መሳቢያ',
  'Should be in the drawer':
      'በመሳቢያው መኖር ያለበት',
  '{float} this morning, {in} in, {out} out.':
      'ጠዋት {float}፣ የገባ {in}፣ የወጣ {out}።',
  'In the drawer this morning':
      'ጠዋት በመሳቢያው የነበረ',
  'the change it started with':
      'የቀኑ መጀመሪያ መልስ ገንዘብ',
  'Counted now':
      'አሁን የተቆጠረ',
  'e.g. a 100 birr note was torn':
      'ለምሳሌ አንድ የ100 ብር ኖት ተቀድዷል',
  'Count again':
      'እንደገና ይቁጠሩ',
  'Exactly right.':
      'ልክ ነው።',
  '{amount} more than expected.':
      'ከሚጠበቀው {amount} ይበልጣል።',
  '{amount} short.':
      '{amount} ጎድሏል።',
  'Counted {counted} against {expected}.':
      'የተቆጠረው {counted}፣ የሚጠበቀው {expected}።',
  'By {name}, {when}.':
      'በ{name}፣ {when}።',
  'someone':
      'አንድ ሰው',
  'Saving the count needs a connection.':
      'ቆጠራውን ለማስቀመጥ ኢንተርኔት ያስፈልጋል።',
  'Credit note':
      'የተመላሽ ደረሰኝ',
  'Other':
      'ሌላ',

  // Related items: at the till when the owner turns it on, and the owner's
  // own picks in the product form.
  'Goes well with {name}':
      'ከዚህ ጋር የሚሄዱ፦ {name}',
  'Show related items at the till':
      'አብረው የሚሄዱ ዕቃዎችን በሽያጭ ገጹ ያሳዩ',
  'After an item is added, what goes with it. The online shop always shows them.':
      'ዕቃ ሲጨመር አብሮት የሚሄደውን ያሳያል። ኦንላይን ሱቁ ሁልጊዜ ያሳያቸዋል።',
  'Show with this product':
      'ከዚህ ዕቃ ጋር የሚታዩ',
  'Optional. Shown first, in this order, in the online shop and at the till.':
      'ግዴታ አይደለም። በዚህ ቅደም ተከተል መጀመሪያ ይታያሉ። በኦንላይን ሱቁ እና በሽያጭ ገጹ ይታያሉ።',

  // The payment check: the till waits until the money is seen to come in
  'Waiting for the money':
      'ገንዘቡን በመጠበቅ ላይ',
  'Ask the customer to pay now. It shows here when the bank’s message comes.':
      'ደንበኛው አሁን እንዲከፍሉ ይጠይቁ። የባንኩ መልዕክት ሲመጣ እዚህ ይታያል።',
  'The money is in':
      'ገንዘቡ ገብቷል',
  '{amount} came in: more than asked.':
      '{amount} ገብቷል፤ ከተጠየቀው ይበልጣል።',
  'It cannot be checked just now':
      'አሁን ማረጋገጥ አልተቻለም',
  'There is no connection. Look at the message on the customer’s phone.':
      'ኢንተርኔት የለም። በደንበኛው ስልክ ላይ ያለውን መልዕክት ይመልከቱ።',
  'The owner’s phone is not heard from':
      'ከባለቤቱ ስልክ መረጃ አልመጣም',
  'Type the number from the customer’s phone.':
      'የክፍያውን ቁጥር ከደንበኛው ስልክ አይተው ይጻፉ።',
  'Last heard from: {when}. Type the number from the customer’s phone.':
      'መጨረሻ የመጣው {when} ነው። የክፍያውን ቁጥር ከደንበኛው ስልክ አይተው ይጻፉ።',
  'Is it one of these?':
      'ከእነዚህ አንዱ ነው?',
  'just now':
      'አሁን',
  '{minutes} min ago':
      'ከ{minutes} ደቂቃ በፊት',
  'This one':
      'ይህ ነው',
  'Type the number':
      'ቁጥሩን ይጻፉ',
  'Save without checking':
      'ሳያረጋግጡ ያስቀምጡ',
  'Payment number':
      'የክፍያ ቁጥር',
  'In the message on the customer’s phone, like DAB1C2D3E4.':
      'በደንበኛው ስልክ በመጣው መልዕክት ላይ አለ፤ ለምሳሌ DAB1C2D3E4።',
  'Checking…':
      'በማረጋገጥ ላይ…',
  'Check the number':
      'ቁጥሩን ያረጋግጡ',
  'Not used before, but its money is not seen yet':
      'ቁጥሩ አዲስ ነው፤ ገንዘቡ ግን ገና አልታየም',
  'The number could not be checked':
      'ቁጥሩን ማረጋገጥ አልተቻለም',
  'Wait a little, or look at the bank’s own page.':
      'ጥቂት ይጠብቁ፣ ወይም የባንኩን ገጽ ይመልከቱ።',
  'Wait a little for the bank’s message.':
      'የባንኩን መልዕክት ጥቂት ይጠብቁ።',
  'It is kept with the payment and checked later.':
      'ከክፍያው ጋር ይቀመጣል፤ በኋላ ይረጋገጣል።',
  'Ask the customer to pay now, then type the payment number.':
      'ደንበኛው አሁን እንዲከፍሉ ይጠይቁ፤ ከዚያ የክፍያውን ቁጥር ይጻፉ።',
  'This number was not used before':
      'ይህ ቁጥር ከዚህ በፊት አልተመዘገበም',
  'See the amount on the bank’s own page.':
      'የብሩን መጠን በባንኩ ገጽ ላይ ይመልከቱ።',
  'Look at the amount and the time on the customer’s phone.':
      'የብሩን መጠንና ሰዓቱን በደንበኛው ስልክ ላይ ይመልከቱ።',
  'It is kept with the payment.':
      'ከክፍያው ጋር ይቀመጣል።',
  'See the bank’s page':
      'የባንኩን ገጽ ይመልከቱ',
  'Do not hand over the goods for this number.':
      'በዚህ ቁጥር ዕቃውን አይስጡ።',
  'Save with this number':
      'በዚህ ቁጥር ያስቀምጡ',
  'No name':
      'ስሙ አልተገለጸም',
  'The money came in: {amount} by {method}':
      'ገንዘቡ ገብቷል፦ {amount} · {method}',
  'Say it aloud':
      'በድምጽ ይናገር',
  'When money comes in, this phone says how much.':
      'ገንዘብ ሲገባ ይህ ስልክ ስንት እንደሆነ ይናገራል።',
  'Hear how it sounds':
      'እንዴት እንደሚናገር ይስሙ',

  // The payment check: the owner's settings
  'Payment check':
      'የገባ ገንዘብ ማረጋገጫ',
  'See that the money really came in':
      'ገንዘቡ በእርግጥ መግባቱን ይዩ',
  'This phone also stops reading the bank’s messages, and the till no longer sees the money come in.':
      'ይህ ስልክ የባንክ መልዕክቶችን ማንበብም ያቆማል። ገንዘብ ሲገባ በሽያጭ ገጹ ላይ ከእንግዲህ አይታይም።',
  'Know that the money came in before the goods go out.':
      'ዕቃው ከመውጣቱ በፊት ገንዘቡ መግባቱን ይወቁ።',
  'The bank’s message comes to your phone, as it does today.':
      'የባንኩ መልዕክት እንደ ዛሬው ወደ ስልክዎ ይመጣል።',
  'The till shows how much came in and from whom, and says it aloud.':
      'የሽያጭ ገጹ ምን ያህል ከማን እንደገባ ያሳያል፤ በድምጽም ይናገራል።',
  'In the evening you see money without a sale, and sales without money.':
      'ማታ ላይ ሽያጭ የሌለውን ገንዘብ እና ገንዘባቸው ያልገባ ሽያጮችን ያያሉ።',
  'Your balance and your other messages are never passed on.':
      'ቀሪ ሂሳብዎ እና ሌሎች መልዕክቶችዎ በፍጹም አይተላለፉም።',
  'This phone':
      'ይህ ስልክ',
  'Phone':
      'ስልክ',
  'Which bank’s messages come to this phone?':
      'ወደዚህ ስልክ የየትኛው ባንክ መልዕክት ይመጣል?',
  'More banks':
      'ሌሎች ባንኮች',
  'We have not seen a message from {banks} yet. Turned on, this page shows whether yours are read.':
      'ከ{banks} የሚመጣ መልዕክት ገና አላየንም። ሲያበሩት የእርስዎ መልዕክቶች መነበባቸው በዚህ ገጽ ይታያል።',
  'Turn it on':
      'ያብሩት',
  'Turn it off':
      'ያጥፉት',
  'What this phone reads':
      'ይህ ስልክ የሚያነበው',
  'Suqe reads the messages that come from {banks}, also while the app is closed.':
      'ሱቄ ከ{banks} የሚመጡ መልዕክቶችን ያነባል፤ መተግበሪያው ተዘግቶም ያነባል።',
  'It passes on the amount, who paid and the payment number, to your shop and to nobody else.':
      'የሚያስተላልፈው የገንዘቡን መጠን፣ የከፋዩን ስም እና የክፍያውን ቁጥር ነው። የሚያስተላልፈው ለሱቅዎ ብቻ ነው።',
  'Your balance and all your other messages stay on this phone.':
      'ቀሪ ሂሳብዎ እና ሌሎች መልዕክቶችዎ ሁሉ ከዚህ ስልክ አይወጡም።',
  'I agree':
      'እስማማለሁ',
  'Without that, this app cannot read the bank’s messages.':
      'ያለዚያ መተግበሪያው የባንክ መልዕክቶችን ማንበብ አይችልም።',
  'Allow it in the phone’s settings':
      'በስልኩ ማስተካከያ (Settings) ይፍቀዱ',
  'Tap the button below. This app’s page opens.':
      'ከታች ያለውን ይንኩ። የዚህ መተግበሪያ ገጽ ይከፈታል።',
  'Tap ⋮ at the top, then “Allow restricted settings”. If it is not there, go on.':
      'ከላይ ያለውን ⋮ ይንኩ፤ ከዚያ “Allow restricted settings” የሚለውን ይንኩ። ከሌለ ይለፉት።',
  'Tap Permissions, then SMS, then Allow.':
      '“Permissions”፣ ከዚያ “SMS”፣ ከዚያ “Allow” የሚለውን ይንኩ።',
  'Come back here.':
      'ወደዚህ ይመለሱ።',
  'Open the settings':
      'ማስተካከያውን ይክፈቱ',
  'It reads messages from {banks}':
      'ከ{banks} የሚመጡ መልዕክቶችን ያነባል',
  'Nothing passed on yet':
      'ገና ምንም አላስተላለፈም',
  'Last in touch: {when}':
      'መጨረሻ የተገናኘው፦ {when}',
  'Android does not let this app read messages any more, so nothing is passed on.':
      'ስልኩ ይህ መተግበሪያ መልዕክት እንዲያነብ አይፈቅድም፤ ስለዚህ ምንም አይተላለፍም።',
  'No connection. It passes on what came in when the connection is back.':
      'ኢንተርኔት የለም። የገባውን ኢንተርኔት ሲመለስ ያስተላልፋል።',
  'No connection just now. It goes on by itself.':
      'አሁን ኢንተርኔት የለም። በራሱ ይቀጥላል።',
  'Suqe did not answer. It tries again by itself.':
      'ሱቄ አልመለሰም። በራሱ እንደገና ይሞክራል።',
  'This app is too old. Get the new one, and it goes on.':
      'ይህ መተግበሪያ አርጅቷል። አዲሱን ይጫኑ፤ ከዚያ ይቀጥላል።',
  'Get the new one':
      'አዲሱን ያውርዱ',
  'To save its battery the phone may hold this app back, and the money shows late at the till.':
      'ስልኩ ባትሪ ለመቆጠብ ይህን መተግበሪያ ሊያዘገየው ይችላል፤ ገንዘቡም በሽያጭ ገጹ ዘግይቶ ይታያል።',
  'Let it work always':
      'ሁልጊዜ እንዲሠራ ይፍቀዱ',
  'Change the banks':
      'ባንኮቹን ይቀይሩ',
  'Stop reading the bank’s messages?':
      'የባንክ መልዕክቶችን ማንበብ ይቁም?',
  'The till no longer sees the money come in from this phone.':
      'በዚህ ስልክ በኩል የሚገባው ገንዘብ በሽያጭ ገጹ ላይ ከእንግዲህ አይታይም።',
  'Stop':
      'ያቁሙ',
  'Stop {phone}?':
      '{phone} ይቁም?',
  'It passes nothing on any more. To begin again, turn it on on that phone.':
      'ከእንግዲህ ምንም አያስተላልፍም። እንደገና ለመጀመር በዚያው ስልክ ላይ ያብሩት።',
  'This phone was stopped from the list below. Turn it on again if it should go on.':
      'ይህ ስልክ ከታች ካለው ዝርዝር እንዲቆም ተደርጓል። እንዲቀጥል ከፈለጉ እንደገና ያብሩት።',
  'An iPhone lets no app read messages. Turn it on on the Android phone that gets them, or let the till ask for the payment number.':
      'አይፎን ላይ መተግበሪያዎች መልዕክት ማንበብ አይችሉም። መልዕክቱ በሚመጣበት የአንድሮይድ ስልክ ላይ ያብሩት። እሱ ከሌለ የሽያጭ ገጹ የክፍያ ቁጥር ይጠይቅ።',
  'This app cannot read messages. The owner’s app can: put it on the one phone that gets the bank’s messages. It takes the place of this app, and everything in it stays.':
      'ይህ መተግበሪያ መልዕክት ማንበብ አይችልም፤ የባለቤቱ መተግበሪያ ግን ይችላል። የባንክ መልዕክት በሚመጣበት አንድ ስልክ ላይ ብቻ ይጫኑት። ይህን መተግበሪያ ይተካል፤ ያለው መረጃ ሁሉ ይቆያል።',
  'Get the owner’s app':
      'የባለቤቱን መተግበሪያ ያውርዱ',
  'Ask Suqe support for the owner’s app:':
      'የባለቤቱን መተግበሪያ ከሱቄ ድጋፍ ይጠይቁ፦',
  'If the phone will not install it, Suqe support can help:':
      'ስልኩ አልጭንም ካለ የሱቄ ድጋፍ ይረዳዎታል፦',
  'Your messages of the last 30 days':
      'ያለፉት 30 ቀናት መልዕክቶችዎ',
  'No message about money coming in was found.':
      'ገንዘብ መግባቱን የሚናገር መልዕክት አልተገኘም።',
  'Messages read: {count}. The last:':
      'የተነበቡ መልዕክቶች፦ {count}። የመጨረሻዎቹ፦',
  'Not read: {count}. They speak of money, in words we do not know yet.':
      'ያልተነበቡ፦ {count}። ስለ ገንዘብ ናቸው፤ አጻጻፋቸውን ግን ገና አናውቅም።',
  'Help us read them':
      'እንድናነባቸው ይርዱን',
  'This look back stays on this phone.':
      'ይህ መረጃ ከዚህ ስልክ አይወጣም።',
  'Names, numbers and amounts are hidden already. Send this to Suqe support, and we teach the app to read them.':
      'ስሞች፣ ቁጥሮች እና የገንዘብ መጠኖች ተደብቀዋል። ይህን ለሱቄ ድጋፍ ይላኩ፤ መተግበሪያው እንዲያነባቸው እናደርጋለን።',
  'At the till':
      'በሽያጭ ገጹ',
  'Wait for the money':
      'ገንዘቡን ይጠብቁ',
  'Ask for the payment number':
      'የክፍያ ቁጥር ይጠይቁ',
  'When no phone reads the messages. A number that was used before is refused.':
      'መልዕክቱን የሚያነብ ስልክ በማይኖርበት ጊዜ። ቀድሞ የተመዘገበ ቁጥር አይቀበልም።',
  'Before a sale paid to {banks} is saved. Whoever sells can always go on without it.':
      'በ{banks} የተከፈለ ሽያጭ ከመቀመጡ በፊት። የሚሸጠው ሰው ሁልጊዜ ሳይጠብቅ መቀጠል ይችላል።',
  'Phones that read messages':
      'መልዕክት የሚያነቡ ስልኮች',
  '{phone} (this phone)':
      '{phone} (ይህ ስልክ)',
  'not heard from yet':
      'ገና መረጃ አልመጣም',
  'heard from {when}':
      'መጨረሻ የተገናኘው {when}',
  'quiet for too long':
      'ለረጅም ጊዜ ዝም ብሏል',
  'Something went wrong.':
      'የሆነ ችግር ተፈጥሯል።',

  // The payment check: the day's money against its sales
  'Money that came in':
      'የገባ ገንዘብ',
  'Today’s, beside today’s sales':
      'የዛሬው፣ ከዛሬ ሽያጮች ጎን',
  'Did this money really come in?':
      'ይህ ገንዘብ በእርግጥ ገብቷል?',
  'Let the bank’s messages on your phone tell you.':
      'ወደ ስልክዎ የሚመጡ የባንክ መልዕክቶች ይንገሩዎት።',
  'No phone reads the bank’s messages yet':
      'የባንክ መልዕክቶችን የሚያነብ ስልክ ገና የለም',
  'Turn it on, and the money that comes in shows here beside your sales.':
      'ያብሩት፤ የሚገባው ገንዘብ ከሽያጮችዎ ጎን እዚህ ይታያል።',
  'The owner of the shop can turn it on.':
      'የሱቁ ባለቤት ሊያበሩት ይችላሉ።',
  '{phone} was last heard from {when}. Money may have come in that is not shown here.':
      'ከ{phone} መጨረሻ መረጃ የመጣው {when} ነው። እዚህ ያልታየ የገባ ገንዘብ ሊኖር ይችላል።',
  'Came in · {count}':
      'የገባ · {count}',
  'With a sale':
      'ሽያጭ ያለው',
  'Without a sale':
      'ሽያጭ የሌለው',
  'Money without a sale':
      'ሽያጭ የሌለው ገንዘብ',
  'Sales without money':
      'ገንዘባቸው ያልገባ ሽያጮች',
  'Seen by the owner':
      'ባለቤቱ ያዩት',
  'Not the shop’s money':
      'የሱቁ ያልሆነ ገንዘብ',
  'Every payment has its money.':
      'የሁሉም ክፍያ ገንዘብ ገብቷል።',
  '{amount} came in without a sale':
      '{amount} ያለ ሽያጭ ገብቷል',
  '{amount} of sales without money':
      'የ{amount} ሽያጭ ገንዘብ አልገባም',
  'No money came in on this day, and no sale is waiting for any.':
      'በዚህ ቀን የገባ ገንዘብ የለም፤ ገንዘብ የሚጠብቅ ሽያጭም የለም።',
  'just came, still looking':
      'አሁን የገባ፤ ሽያጩ እየተፈለገ ነው',
  'just now, may still come':
      'አሁን የተሸጠ፤ ገንዘቡ ሊመጣ ይችላል',
  'only {amount} came in':
      'የገባው {amount} ብቻ ነው',
  '{amount} too much':
      'ከሽያጩ {amount} ይበልጣል',
  'Debt paid · {number}':
      'የተከፈለ ዱቤ · {number}',
  'Which sale was it for?':
      'የየትኛው ሽያጭ ነው?',
  'No sale of this day is waiting for its money.':
      'በዚህ ቀን ገንዘብ የሚጠብቅ ሽያጭ የለም።',
  'Which money was for it?':
      'ለዚህ የተከፈለው የትኛው ነው?',
  'No money of this day is left without a sale.':
      'በዚህ ቀን ሽያጭ የሌለው ገንዘብ የለም።',
  'It is not the shop’s money':
      'የሱቁ ገንዘብ አይደለም',
  'It is the shop’s money':
      'የሱቁ ገንዘብ ነው',
  'I saw this money in the account':
      'ይህን ገንዘብ በባንክ ሂሳቤ አይቼዋለሁ',
  'It was not for this sale':
      'የዚህ ሽያጭ አይደለም',
  'Open {what}':
      '{what} ይክፈቱ',
  'Put together: {what}.':
      'ተያይዟል፦ {what}።',
  'Taken apart.':
      'ተለያይቷል።',
  'Left out of the shop’s money.':
      'ከሱቁ ገንዘብ ውጪ ተደርጓል።',
  'Counted with the shop’s money again.':
      'እንደገና ከሱቁ ገንዘብ ጋር ተቆጥሯል።',
  'Kept: you saw it yourself.':
      'ተመዝግቧል፦ እርስዎ ራስዎ አይተዋል።',
  'Undone.':
      'ተመልሷል።',
  'The last payments are still being looked for.':
      'የመጨረሻዎቹ ክፍያዎች ገና እየተፈለጉ ነው።',
  'Send a reminder':
      'በመልዕክት ያስታውሷቸው',
  'Write to {name}':
      'ለ{name} መልዕክት',
  'Write to them':
      'መልዕክት ይላኩላቸው',
  'Thank them':
      'ያመስግኗቸው',
  'Change the words':
      'ቃላቱን ይቀይሩ',
  'Your words at the end':
      'የመልዕክቱ መጨረሻ በራስዎ ቃላት',
  'Use these words every time':
      'ሁልጊዜ እነዚህን ቃላት ይጠቀሙ',
  'SMS':
      'ኤስኤምኤስ',
  'Written down: a message today.':
      'ተመዝግቧል፦ ዛሬ መልዕክት ተልኳል።',
  'It was not sent':
      'አልተላከም',
  'You send it yourself. Suqe sends nothing to your customers.':
      'የሚልኩት እርስዎ ራስዎ ነዎት። ሱቄ ለደንበኞችዎ ምንም አይልክም።',
  'Their page can say where to pay.':
      'የት እንደሚከፍሉ ገጻቸው ላይ ማየት ይችላሉ።',
  'Write your accounts':
      'የባንክ ሂሳብዎን ይጻፉ',
  'Last message: {when}':
      'የመጨረሻው መልዕክት፦ {when}',
  'They opened their page: {when}':
      'ገጻቸውን የከፈቱት፦ {when}',
  'Their own page':
      'የደንበኛው ገጽ',
  'They see what they took, what they paid and what is left.':
      'የወሰዱትን፣ የከፈሉትንና የቀረውን ያያሉ።',
  'See their page':
      'ገጻቸውን ይዩ',
  'Close this link':
      'ሊንኩን ይዝጉ',
  'Close this link?':
      'ሊንኩ ይዘጋ?',
  'Whoever has it cannot open the page any more.':
      'ሊንኩ ያለው ሰው ከእንግዲህ ገጹን መክፈት አይችልም።',
  'They say they paid':
      '“ከፍያለሁ” ብለዋል',
  'Customers who say they paid':
      '“ከፍያለሁ” ያሉ ደንበኞች',
  'It came':
      'ገብቷል',
  'It did not come':
      'አልገባም',
  'Look in your account first. “It came” takes it off what they owe.':
      'መጀመሪያ የባንክ ሂሳብዎን ይመልከቱ። “ገብቷል” ሲሉ ከዕዳቸው ይቀነሳል።',
  'They see on their page that it was not found.':
      'ገንዘቡ እንዳልተገኘ ገጻቸው ላይ ያያሉ።',
  'They owe {amount} in all. A payment goes to what is due first.':
      'ጠቅላላ ዕዳቸው {amount} ነው። ክፍያው ቀኑ ከቀረበው ይጀምራል።',
  '{amount} taken. {left} is left.':
      '{amount} ተቀብለዋል። የቀረው {left} ነው።',
  'Yes, another':
      'አዎ፣ ሌላ ነው',
  'No, the same one':
      'አይ፣ ያው ነው',
  'Nothing at the moment.':
      'አሁን ምንም የለም።',
  'Write an old debt':
      'የቆየ ዱቤ ይጻፉ',
  'What they owed before you had Suqe. No stock is taken off.':
      'ሱቄን ከመጀመርዎ በፊት የነበረ ዕዳ። ከክምችት ምንም አይቀነስም።',
  'What for':
      'ለምን',
  'optional — sugar and oil, say':
      'ግዴታ አይደለም — ለምሳሌ ስኳርና ዘይት',
  'When they took it':
      'የወሰዱበት ቀን',
  'To be paid by':
      'የመክፈያ ቀን',
  'Written down for {name}.':
      'በ{name} ስም ተመዝግቧል።',
  'One more':
      'ሌላ ይጨምሩ',
  'Take it back':
      'ይሰርዙት',
  'Take this debt back?':
      'ይህ ዱቤ ይሰረዝ?',
  'They no longer owe it. It stays on record, with the reason.':
      'ከእንግዲህ ይህ ዕዳ የለባቸውም። ከምክንያቱ ጋር ተመዝግቦ ይቆያል።',
  'Written on the wrong customer, say':
      'ለምሳሌ፦ በሌላ ደንበኛ ስም ተጽፏል',
  'Taken back.':
      'ተሰርዟል።',
  'Also owes {amount} besides this':
      'ከዚህ ሌላ ተጨማሪ {amount} ዕዳ አለባቸው',
  'part of {amount} paid at once':
      'በአንድ ጊዜ ከተከፈለው {amount} ውስጥ',
  'They paid several debts at once. It is undone on all of them.':
      'የብዙ ዱቤዎች ክፍያ በአንድ ጊዜ ነው። ከሁሉም ላይ ይቀለበሳል።',
  'Where customers pay':
      'ደንበኞች የሚከፍሉበት',
  'Your telebirr and bank account numbers':
      'የቴሌብርና የባንክ ሂሳብ ቁጥሮችዎ',
  'Your accounts show on each customer’s own page, with a button to copy the number.':
      'ሂሳብዎ በእያንዳንዱ ደንበኛ ገጽ ላይ ይታያል። ደንበኛው ቁጥሩን መቅዳት ይችላሉ።',
  'None yet.':
      'ገና የለም።',
  'None yet. The owner of the shop writes them.':
      'ገና የለም። የሱቁ ባለቤት ይጽፉታል።',
  'Add an account':
      'ሂሳብ ይጨምሩ',
  'Change this account':
      'ይህን ሂሳብ ይቀይሩ',
  'Bank':
      'ባንክ',
  'Another bank':
      'ሌላ ባንክ',
  'Name of the bank':
      'የባንኩ ስም',
  'Account number':
      'የሂሳብ ቁጥር',
  'Name on the account':
      'የሂሳቡ ባለቤት ስም',
  'Removed.':
      'ተነስቷል።',
  'by itself, from the bank’s message':
      'ከባንኩ መልዕክት በራሱ የተመዘገበ',
  'Or was it for a debt? Whose?':
      'ወይስ የዱቤ ክፍያ ነው? የማን?',
  'Everybody who owes':
      'ዕዳ ያለባቸው ሁሉ',
  'Taken off what {name} owes.':
      'ከ{name} ዕዳ ላይ ተቀንሷል።',
  'It was not for this debt':
      'የዚህ ዱቤ አይደለም',
  'paid like this before':
      'ከዚህ በፊትም እንዲህ ከፍለዋል',
  'the same phone':
      'ስልኩ አንድ ነው',
  'the same name':
      'ስሙ አንድ ነው',
  'owes just this':
      'ዕዳቸው ልክ ይህን ያህል ነው',

  // How the day went, and having it come on Telegram
  'Evening message':
      'የማታ መልዕክት',
  'All is good, or where to look':
      'ሁሉም ልክ ነው፣ ወይም የት እንደሚመለከቱ',
  'All is good, or where to look. It can come on Telegram every evening.':
      'ሁሉም ልክ ነው፣ ወይም የት እንደሚመለከቱ። በየማታው በቴሌግራም ሊመጣ ይችላል።',
  'How did the day go?':
      'ቀኑ እንዴት ነበር?',
  'The day before':
      'ያለፈው ቀን',
  'The next day':
      'ቀጣዩ ቀን',
  'On Telegram every evening':
      'በየማታው በቴሌግራም',
  'This is not turned on yet. Suqe support turns it on, once. Until then, read it here.':
      'ይህ ገና አልበራም። የሱቄ ድጋፍ አንድ ጊዜ ያበራዋል። እስከዚያ እዚህ ያንብቡት።',
  'One message each evening: all is good, or where to look.':
      'በየማታው አንድ መልዕክት፦ ሁሉም ልክ ነው፣ ወይም የት እንደሚመለከቱ።',
  'Read it wherever you are. You need not open Suqe.':
      'የትም ሆነው ያንብቡት። ሱቄን መክፈት አያስፈልግም።',
  'It goes through Telegram. It names no customer and no worker.':
      'በቴሌግራም በኩል ይሄዳል። የደንበኛ ወይም የሰራተኛ ስም አይጠራም።',
  'Connect Telegram':
      'ቴሌግራም ያገናኙ',
  'Telegram does not answer just now. Until it does, read it here.':
      'ቴሌግራም አሁን አይመልስም። እስኪመልስ ድረስ እዚህ ያንብቡት።',
  'Next: {day}, {time}':
      'ቀጣዩ፦ {day}፣ {time}',
  'Stopped. It does not come now.':
      'ቆሟል። አሁን አይመጣም።',
  'You blocked it on Telegram, so it cannot come. Connect it again.':
      'በቴሌግራም ላይ ስላገዱት ሊመጣ አይችልም። እንደገና ያገናኙት።',
  'Send it every evening':
      'በየማታው ይላክ',
  'When it comes':
      'የሚመጣበት ሰዓት',
  'When should it come?':
      'ስንት ሰዓት ላይ ይምጣ?',
  'Best after you close, when the drawer is counted.':
      'ሱቁ ተዘግቶ መሳቢያው ከተቆጠረ በኋላ ይሻላል።',
  'Its language':
      'የመልዕክቱ ቋንቋ',
  'Disconnect Telegram':
      'የቴሌግራም ግንኙነቱን ያቋርጡ',
  'Disconnect Telegram?':
      'የቴሌግራም ግንኙነቱ ይቋረጥ?',
  'The message no longer comes. You can connect again any time.':
      'መልዕክቱ ከእንግዲህ አይመጣም። በፈለጉ ጊዜ እንደገና ማገናኘት ይችላሉ።',
  'Disconnect':
      'ያቋርጡ',
  'Who else gets it':
      'ሌሎች የሚደርሳቸው',
  'Stop it for {name}?':
      '{name} ከእንግዲህ እንዳይደርሳቸው ይቁም?',
  'The evening message no longer comes to them. While they see the day’s sales, they can connect again.':
      'የማታ መልዕክት ከእንግዲህ አይደርሳቸውም። የቀኑን ሽያጭ እስካዩ ድረስ እንደገና ማገናኘት ይችላሉ።',

  // Pressing START on Telegram
  'Tap the button below. Telegram opens.':
      'ከታች ያለውን ይንኩ። ቴሌግራም ይከፈታል።',
  'Press START there, at the bottom.':
      'እዚያ ከታች START የሚለውን ይንኩ።',
  'Open Telegram':
      'ቴሌግራምን ይክፈቱ',
  'Waiting for you to press START…':
      'START እስኪነኩ በመጠበቅ ላይ…',
  'Is Telegram on another phone?':
      'ቴሌግራም ያለው በሌላ ስልክ ላይ ነው?',
  'Point that phone’s camera at this, then press START there.':
      'የዚያን ስልክ ካሜራ ወደዚህ ያዙሩ፤ ከዚያ እዚያ START ይንኩ።',
  'Or send this number to @{bot} on Telegram:':
      'ወይም ይህን ቁጥር በቴሌግራም ለ @{bot} ይላኩ፦',
  'This took too long, so the number no longer works.':
      'ጊዜው ስላለፈ ቁጥሩ ከእንግዲህ አይሰራም።',
  'Begin again':
      'እንደገና ይጀምሩ',
  'Telegram is connected':
      'ቴሌግራም ተገናኝቷል',
  'It goes to {name}.':
      'የሚደርሰው፦ {name}።',
  'The first message is there already.':
      'የመጀመሪያው መልዕክት እዚያ ደርሷል።',

  // Where the evening message leads
  'Stock changed by hand':
      'በእጅ የተቀየረ ክምችት',
  'Nothing was changed by hand on this day':
      'በዚህ ቀን በእጅ የተቀየረ ነገር የለም',
  'Cancelled · {day}':
      'የተሰረዘ · {day}',
  'Nothing was cancelled on this day':
      'በዚህ ቀን የተሰረዘ ሽያጭ የለም',
  'Nothing was sold on this day':
      'በዚህ ቀን የተሸጠ ነገር የለም',
  'Cancelled: {when}':
      'የተሰረዘው፦ {when}',
  'Cancelled by {name}, {when}':
      'የሰረዙት፦ {name}፣ {when}',

  // Five items a day, counted on the shelf
  'Count five items':
      '5 ዕቃ ይቁጠሩ',
  'Two minutes a day. The app picks them.':
      'በቀን 2 ደቂቃ። ዕቃዎቹን መተግበሪያው ይመርጣል።',
  'The app picks five items of this shop.':
      'መተግበሪያው ከሱቁ 5 ዕቃ ይመርጣል።',
  'Count them on the shelf, and type how many are there.':
      'መደርደሪያ ላይ ይቁጠሯቸው፤ ስንት እንዳሉም ይጻፉ።',
  'Then it says whether any are missing.':
      'ከዚያ የጎደለ ካለ ይነግርዎታል።',
  'It takes about two minutes. Nobody knows beforehand which ones come.':
      'ወደ 2 ደቂቃ ይወስዳል። የትኞቹ እንደሚመረጡ ማንም አስቀድሞ አያውቅም።',
  'Begin':
      'ይጀምሩ',
  'Not counted yet':
      'ገና አልተቆጠረም',
  'Nobody counted on this day':
      'በዚህ ቀን ማንም አልቆጠረም',
  'Counted: {done} of {total}':
      'የተቆጠረ፦ {done} ከ{total}',
  'One item does not fit':
      'አንድ ዕቃ አልገጠመም',
  '{count} items do not fit':
      '{count} ዕቃ አልገጠመም',
  'All {count} are right':
      '{count}ቱም ልክ ናቸው',
  'Done for today. Tomorrow the app picks others.':
      'የዛሬው አልቋል። ነገ ሌሎች ይመረጣሉ።',
  'Right':
      'ልክ ነው',
  '{count} missing':
      '{count} ጎድሏል',
  '{count} more than the books say':
      'ከሚጠበቀው {count} ይበልጣል',
  'worth {amount}':
      'ዋጋው {amount}',
  'Count it once more':
      'አንዴ እንደገና ይቁጠሩ',
  'That does not fit. Look in other places too, then count once more.':
      'ቁጥሩ አልገጠመም። ሌላ ቦታም ካለ ይዩ፤ ከዚያ አንዴ እንደገና ይቁጠሩ።',
  'How many are there?':
      'ስንት አለ?',
  'Loose ones':
      'ነጠላ',
  'Together {count}':
      'በጠቅላላ {count}',
  'It was counted only once.':
      'የተቆጠረው አንዴ ብቻ ነው።',
  'At first it was {count}.':
      'መጀመሪያ የተቆጠረው {count} ነበር።',
  'It fits only since the app said how many there should be.':
      'የገጠመው መተግበሪያው ስንት መኖር እንዳለበት ከተናገረ በኋላ ነው።',
  '{count} were sold before the count, on a phone without a connection.':
      'ከቆጠራው በፊት {count} ኢንተርኔት በሌለው ስልክ ተሽጧል።',
  'Last right on {day}.':
      'ለመጨረሻ ጊዜ ልክ የነበረው {day} ነው።',
  'Last right on {day}, counted by {name}.':
      'ለመጨረሻ ጊዜ ልክ የነበረው {day} ነው። የቆጠሩት፦ {name}።',
  'The stock was put right.':
      'ክምችቱ ተስተካክሏል።',
  'The stock was put right by {name}.':
      'ክምችቱን ያስተካከሉት፦ {name}።',
  'Was it sold, and the sale not written down? Write it down, then count again.':
      'ተሸጦ ሳይመዘገብ ቀርቷል? ሽያጩን ይመዝግቡ፤ ከዚያ እንደገና ይቁጠሩ።',
  'Did goods come in that are not written down? Write them down, then count again.':
      'ገብቶ ያልተመዘገበ ዕቃ አለ? ይመዝግቡት፤ ከዚያ እንደገና ይቁጠሩ።',
  'Next item':
      'ቀጣዩ ዕቃ',
  'Do you know why?':
      'ምክንያቱን ያውቃሉ?',
  'e.g. two broke this morning':
      'ለምሳሌ ጠዋት 2 ተሰብረዋል',
  'Change the note':
      'ማስታወሻውን ይቀይሩ',
  'Put the stock right':
      'ክምችቱን ያስተካክሉ',
  'Put the stock right?':
      'ክምችቱ ይስተካከል?',
  'Put right':
      'ያስተካክሉ',
  '{count} are taken off the stock.':
      '{count} ከክምችቱ ይቀነሳል።',
  '{count} are added to the stock.':
      '{count} ወደ ክምችቱ ይጨመራል።',
  'The evening message still says that they were missing.':
      'መጉደሉ ግን በማታ መልዕክቱ ላይ ይቆያል።',
  'Some sales on this phone are not sent yet. What was sold in them may seem to be missing.':
      'በዚህ ስልክ ያልተላከ ሽያጭ አለ። በእሱ የተሸጠው የጎደለ ሊመስል ይችላል።',
  'See what waits':
      'የሚጠብቀውን ይዩ',
  'No connection. Your number is still here.':
      'ኢንተርኔት የለም። የጻፉት ቁጥር አልጠፋም።',
  '{items} left to count':
      'ለመቁጠር የቀረ፦ {items}',
  'Not counted: {branches}':
      'ያልተቆጠረ፦ {branches}',

  // ------------------------------------------------------------------ //
  // lib/screens/prices_screen.dart, lib/widgets/price_card.dart
  // ------------------------------------------------------------------ //
  'Prices to look at':
      'ዋጋ ይመልከቱ',
  'What sells too cheaply, and raising prices':
      'በርካሽ የሚሸጥ ዕቃ፣ እና ዋጋ መጨመር',
  '1 price to look at':
      '1 ዋጋ ይመልከቱ',
  '{count} prices to look at':
      '{count} ዋጋዎችን ይመልከቱ',
  'You earn much less than before.':
      'ከቀድሞው በጣም ያነሰ ያተርፋሉ።',
  'It earns you nothing.':
      'ምንም አያተርፍልዎትም።',
  '1 of them earns you nothing.':
      'ከእነዚህ 1 ምንም አያተርፍም።',
  '{count} of them earn you nothing.':
      'ከእነዚህ {count} ምንም አያተርፉም።',
  'You sell it for {price}, so you make nothing on it.':
      'በ{price} ይሸጡታል፤ ስለዚህ ምንም አያተርፉበትም።',
  'You sell it for {price}. That is less than this cost.':
      'በ{price} ይሸጡታል። ከዚህ የግዢ ዋጋ ያነሰ ነው።',
  'This price is too low for what you just paid.':
      'አሁን ለከፈሉት ይህ ዋጋ ትንሽ ነው።',
  'These prices are too low for what you just paid.':
      'አሁን ለከፈሉት እነዚህ ዋጋዎች ትንሽ ናቸው።',
  'This price is too low for what you last paid.':
      'በመጨረሻ ለከፈሉት ይህ ዋጋ ትንሽ ነው።',
  'These prices are too low for what you last paid.':
      'በመጨረሻ ለከፈሉት እነዚህ ዋጋዎች ትንሽ ናቸው።',
  'You sell it for':
      'የሚሸጡበት',
  'It cost you':
      'የገዙበት',
  'today':
      'ዛሬ',
  'with transport':
      'ከትራንስፖርት ጋር',
  'You make nothing on it.':
      'ምንም አያተርፉበትም።',
  'When you buy it again, you are {amount} short on each {unit}.':
      'መልሰው ሲገዙ በእያንዳንዱ {unit} {amount} ይጎድልዎታል።',
  'Now you make only {now} on each {unit}.':
      'አሁን በእያንዳንዱ {unit} {now} ብቻ ያተርፋሉ።',
  'You used to make {before} on each {unit}. Now it is {now}.':
      'በእያንዳንዱ {unit} {before} ያተርፉ ነበር። አሁን {now} ነው።',
  'The cost is at least twice what it was. Is it right?':
      'የግዢ ዋጋው ከቀድሞው እጥፍ ወይም በላይ ነው። ትክክል ነው?',
  'Correct the cost':
      'የግዢ ዋጋውን ያስተካክሉ',
  'Purchase {number} itself stays as you wrote it.':
      'ግዢ {number} ግን እንደጻፉት ይቆያል።',
  'Change to {price}':
      'ወደ {price} ይቀይሩ',
  'Another price':
      'ሌላ ዋጋ',
  'Higher than {price}':
      'ከ{price} በላይ ይሁን',
  'Leave it':
      'እንዳለ ይቆይ',
  'It sells for {price} now.':
      'አሁን በ{price} ይሸጣል።',
  'It stays at {price}. You hear of it again when it costs you more.':
      'በ{price} ይቆያል። የግዢ ዋጋው እንደገና ሲጨምር ይነገርዎታል።',
  'The cost is {amount} now. The price is fine.':
      'የግዢ ዋጋው አሁን {amount} ነው። የሚሸጡበት ዋጋ ጥሩ ነው።',
  'This is no longer among your goods.':
      'ይህ ዕቃ ከዕቃዎችዎ ውስጥ የለም።',
  'Somebody else changed this price meanwhile. It is {price} now.':
      'ይህ ዋጋ በሌላ ሰው ተቀይሯል። አሁን {price} ነው።',
  'Put the old price back':
      'ወደ ቀድሞው ዋጋ ይመልሱ',
  'Put the old prices back':
      'ወደ ቀድሞው ዋጋ ይመልሱ',
  'Put the old prices back?':
      'የቀድሞው ዋጋ ይሁን?',
  // Beside 'Back', which is ይመለሱ: one letter apart is too near.
  'Put back':
      'አዎ፣ ይሁን',
  'A price that was changed again since then stays.':
      'ከዚያ በኋላ እንደገና የተቀየረ ዋጋ ግን አይመለስም።',
  '1 price is as it was.':
      '1 ዋጋ ወደ ቀድሞው ተመልሷል።',
  '{count} prices are as they were.':
      '{count} ዋጋዎች ወደ ቀድሞው ተመልሰዋል።',
  '{count} stayed: changed again since then.':
      '{count} አልተመለሰም፦ ከዚያ በኋላ ተቀይሯል።',
  '{count} left alone: somebody else changed the price meanwhile.':
      '{count} ታልፏል፦ ዋጋው በሌላ ሰው ተቀይሯል።',
  'Nothing sells too cheaply':
      'በርካሽ የሚሸጥ ዕቃ የለም',
  'When you buy at a higher price, you see here which price to raise.':
      'ዕቃ ሲወደድብዎ የትኛውን ዋጋ እንደሚጨምሩ እዚህ ያያሉ።',
  'Change them all':
      'ሁሉንም ይቀይሩ',
  'Change these prices?':
      'እነዚህ ዋጋዎች ይቀየሩ?',
  'Change {count} prices':
      '{count} ዋጋዎችን ይቀይሩ',
  '1 price changed':
      '1 ዋጋ ተቀይሯል',
  '{count} prices changed':
      '{count} ዋጋዎች ተቀይረዋል',
  'Raise many at once':
      'ብዙ ዋጋ በአንድ ጊዜ ይጨምሩ',
  'All of {kind}':
      '{kind} ሁሉ',
  'One kind of goods, or all of them':
      'አንድ ዓይነት ዕቃ፣ ወይም ሁሉንም',
  'Another kind of goods, or all of them':
      'ሌላ ዓይነት ዕቃ፣ ወይም ሁሉንም',
  'Raised lately':
      'በቅርቡ የተጨመሩ',
  '1 price':
      '1 ዋጋ',
  '{count} prices':
      '{count} ዋጋዎች',
  'All goods':
      'ሁሉም ዕቃ',

  // ------------------------------------------------------------------ //
  // lib/screens/raise_prices_screen.dart
  // ------------------------------------------------------------------ //
  'Raise prices':
      'ዋጋ ይጨምሩ',
  'No goods with a price yet':
      'ዋጋ ያለው ዕቃ ገና የለም',
  '{count} cost you more now':
      '{count} ተወዷል',
  'None of these costs you more now.':
      'ከእነዚህ ውስጥ የተወደደ የለም።',
  '{dearer} of {goods} cost you more now.':
      'ከ{goods} ዕቃ {dearer} ተወዷል።',
  'Mostly {percent}% more.':
      'አብዛኛው በ{percent}% ጨምሯል።',
  '1 of {goods} costs you {percent}% more now.':
      'ከ{goods} ዕቃ 1 በ{percent}% ተወዷል።',
  'How much higher?':
      'በምን ያህል ይጨመር?',
  'At most {percent}%':
      'ቢበዛ {percent}%',
  'Leave out goods whose price the government sets.':
      'መንግሥት ዋጋውን የሚወስንለትን ዕቃ ይተዉት።',
  'Search for goods':
      'ዕቃ ይፈልጉ',
  'Show all goods again':
      'ሁሉንም ዕቃ እንደገና ያሳዩ',
  '{count} of {total} chosen':
      'ከ{total} ዕቃ {count} ተመርጧል',
  'Stays at {price}: too little to change it.':
      'በ{price} ይቆያል፦ ጭማሪው በጣም ትንሽ ነው።',
  'Its price was just changed':
      'ዋጋው በቅርቡ ተቀይሯል',
  'It costs you {amount}':
      'የገዙበት {amount} ነው',
  'Choose at least one':
      'ቢያንስ አንድ ይምረጡ',
  'Raise 1 price':
      'የ1 ዕቃ ዋጋ ይጨምሩ',
  'Raise {count} prices':
      'የ{count} ዕቃ ዋጋ ይጨምሩ',
};
