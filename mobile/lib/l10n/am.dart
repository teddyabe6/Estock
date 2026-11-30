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
};
