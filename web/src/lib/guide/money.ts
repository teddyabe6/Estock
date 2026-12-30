import type { Topic } from "./types";

/** Whether the money came in, where it went, what is in the drawer, and what is earned. */
export const money: Topic[] = [
  {
    slug: "payment-check",
    icon: "message",
    title: { en: "Know that the money came in", am: "ገንዘቡ መግባቱን ማወቅ" },
    lead: {
      en: "Paid by telebirr or the bank? The till waits for the bank's own message before the goods go.",
      am: "በቴሌብር ወይም በባንክ ሲከፈል፣ ዕቃው ከመውጣቱ በፊት የሽያጭ ገጹ የባንኩን መልዕክት ይጠብቃል።",
    },
    who: "sells",
    parts: [
      {
        title: { en: "Turn it on, once", am: "አንድ ጊዜ ማብራት" },
        intro: {
          en: "The owner does this, on the Android phone that gets the bank's messages.",
          am: "ይህን የሚያደርገው ባለቤቱ ነው፤ የባንክ መልዕክት በሚመጣበት የአንድሮይድ ስልክ ላይ።",
        },
        steps: [
          {
            en: "Open [[More]], then [[Payment check]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የገባ ገንዘብ ማረጋገጫ]]ን ይክፈቱ።",
          },
          {
            en: "Tap [[Get the owner’s app]] and install it. It takes the place of this app, and everything stays.",
            am: "[[የባለቤቱን መተግበሪያ ያውርዱ]]ን ነክተው ይጫኑት። ይህን መተግበሪያ ይተካል፤ መረጃዎ ሁሉ ይቆያል።",
            shot: "paycheck-app",
          },
          {
            en: "Open the same page again. Choose the banks that send you messages, and tap [[Turn it on]].",
            am: "ይህንኑ ገጽ እንደገና ይክፈቱ። መልዕክት የሚልኩልዎትን ባንኮች መርጠው [[ያብሩት]]ን ይንኩ።",
          },
          {
            en: "Read what the phone will read, and tap [[I agree]]. When Android asks about SMS, allow it.",
            am: "ስልኩ ምን እንደሚያነብ አይተው [[እስማማለሁ]]ን ይንኩ። አንድሮይድ ስለ ኤስኤምኤስ ሲጠይቅ ይፍቀዱ።",
          },
        ],
        tip: {
          en: "If the phone will not install it, call Suqe support. If Android refuses the SMS, Suqe shows you which settings to open, one step at a time.",
          am: "ስልኩ አልጭንም ካለ ለሱቄ ድጋፍ ይደውሉ። አንድሮይድ ኤስኤምኤስ ከከለከለ፣ የትኛውን ማስተካከያ እንደሚከፍቱ ሱቄ ደረጃ በደረጃ ያሳይዎታል።",
        },
      },
      {
        title: { en: "At the till", am: "በሽያጭ ገጹ" },
        steps: [
          {
            en: "Sell as always. Under [[Payment]] choose telebirr or the bank, then tap [[Complete sale]].",
            am: "እንደ ሁልጊዜው ይሽጡ። [[ክፍያ]] ላይ ቴሌብር ወይም ባንክ መርጠው [[ሽያጩን ይጨርሱ]]ን ይንኩ።",
          },
          {
            en: "The till waits. Ask the customer to pay now.",
            am: "የሽያጭ ገጹ ይጠብቃል። ደንበኛው አሁን እንዲከፍሉ ይጠይቁ።",
            shot: "paycheck-wait",
          },
          {
            en: "When the bank's message comes, Suqe says the amount aloud and saves the sale by itself.",
            am: "የባንኩ መልዕክት ሲመጣ ሱቄ የብሩን መጠን በድምጽ ይናገራል። ሽያጩንም ራሱ ያስቀምጣል።",
            shot: "paycheck-in",
          },
        ],
      },
      {
        title: { en: "When it does not go like that", am: "እንደዚህ ካልሆነ" },
        points: [
          {
            en: "Two people sent the same amount? Tap your customer's name.",
            am: "ሁለት ሰው እኩል ገንዘብ ልኳል? የደንበኛዎን ስም ይንኩ።",
          },
          {
            en: "No message yet? Tap [[Type the number]], and write the payment number from the customer's phone.",
            am: "መልዕክቱ ገና አልመጣም? [[ቁጥሩን ይጻፉ]]ን ነክተው በደንበኛው ስልክ ያለውን የክፍያ ቁጥር ይጻፉ።",
          },
          {
            en: "[[Save without checking]] always works. That sale is on the list in the evening.",
            am: "[[ሳያረጋግጡ ያስቀምጡ]] ሁልጊዜ ይሠራል። ያ ሽያጭ ማታ በዝርዝሩ ላይ ይታያል።",
          },
        ],
        careful: {
          en: "Suqe says the number was used already? Do not hand over the goods. That is an old payment.",
          am: "ሱቄ ቁጥሩ ቀድሞ ተመዝግቧል ካለ ዕቃውን አይስጡ። የቆየ ክፍያ ነው።",
        },
      },
      {
        title: { en: "In the evening", am: "ማታ" },
        steps: [
          {
            en: "Open [[More]], then [[End of day]], and tap [[Money that came in]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የቀኑ መዝጊያ]]ን ከፍተው [[የገባ ገንዘብ]]ን ይንኩ።",
          },
          {
            en: "Money without a sale? Tap it, and choose the sale it was for, or whose debt.",
            am: "ሽያጭ የሌለው ገንዘብ አለ? ነክተው ሽያጩን ወይም የማን ዱቤ እንደሆነ ይምረጡ።",
            shot: "paycheck-evening",
          },
          {
            en: "A sale without money? Ask whoever sold it, and look in your account.",
            am: "ገንዘቡ ያልገባ ሽያጭ አለ? የሸጠውን ሰው ይጠይቁ፤ የባንክ ሂሳብዎንም ይመልከቱ።",
          },
        ],
        tip: {
          en: "Money from a friend came in too? The owner taps it, then [[It is not the shop’s money]].",
          am: "ከጓደኛ የተላከ ገንዘብም ገብቷል? ባለቤቱ ነክቶ [[የሱቁ ገንዘብ አይደለም]]ን ይምረጥ።",
        },
        careful: {
          en: "A message can be made up too. For a large amount, look in the account itself.",
          am: "ሐሰተኛ መልዕክትም ሊላክ ይችላል። ገንዘቡ ብዙ ከሆነ የባንክ ሂሳብዎን ይመልከቱ።",
        },
      },
      {
        title: { en: "When a customer pays what they owe", am: "ደንበኛ ዕዳቸውን ሲከፍሉ" },
        points: [
          {
            en: "They send it by telebirr or the bank. When Suqe knows who paid, it comes off their debt by itself, and you are told.",
            am: "በቴሌብር ወይም በባንክ ይልካሉ። ሱቄ ከፋዩን ካወቀ፣ ገንዘቡ በራሱ ከዕዳቸው ይቀነሳል። ለእርስዎም ይነግርዎታል።",
          },
          {
            en: "It knows them when they paid this way before, or when the name and the phone are theirs.",
            am: "የሚያውቃቸው ከዚህ በፊትም እንዲህ ከከፈሉ፣ ወይም ስሙና ስልኩ የእነሱ ሲሆን ነው።",
          },
          {
            en: "It can take an hour or two: first Suqe makes sure the money was not for a sale.",
            am: "አንድ ወይም ሁለት ሰዓት ሊቆይ ይችላል። ሱቄ መጀመሪያ የሽያጭ ገንዘብ አለመሆኑን ያረጋግጣል።",
          },
          {
            en: "Not sure who it was? Then it waits in the evening's list, and you say whose debt it was.",
            am: "ከፋዩን ካላወቀ ገንዘቡ በማታው ዝርዝር ይጠብቃል። የማን ዱቤ እንደሆነ እርስዎ ይመርጣሉ።",
          },
        ],
        tip: {
          en: "Ask customers to tap “I have paid” on ((remind|their own page)). With the payment's number, Suqe need not guess.",
          am: "ደንበኞች ((remind|በራሳቸው ገጽ)) ላይ “ከፍያለሁ”ን እንዲነኩ ይንገሯቸው። የክፍያ ቁጥሩ ካለ ሱቄ ወዲያው ያገኘዋል።",
        },
      },
      {
        title: { en: "Only an iPhone?", am: "አይፎን ብቻ ካለዎት" },
        points: [
          {
            en: "An iPhone lets no app read messages. Turn on [[Ask for the payment number]] on the same page.",
            am: "አይፎን ላይ መተግበሪያ መልዕክት ማንበብ አይችልም። በዚያው ገጽ [[የክፍያ ቁጥር ይጠይቁ]]ን ያብሩ።",
            shot: "paycheck-number",
          },
          {
            en: "The till then asks for the number on the customer's phone, and refuses one used before.",
            am: "የሽያጭ ገጹ በደንበኛው ስልክ ያለውን ቁጥር ይጠይቃል። ቀድሞ የተመዘገበ ቁጥር አይቀበልም።",
          },
        ],
      },
      {
        title: { en: "What Suqe reads, and what it does not", am: "ሱቄ የሚያነበውና የማያነበው" },
        points: [
          {
            en: "Only messages from the banks you chose. It passes on the amount, who paid, the number and the time.",
            am: "የሚያነበው እርስዎ የመረጧቸውን ባንኮች መልዕክት ብቻ ነው። መጠኑን፣ ከፋዩን፣ ቁጥሩንና ሰዓቱን ያስተላልፋል።",
          },
          {
            en: "Your balance and your other messages stay on that phone.",
            am: "ቀሪ ሂሳብዎና ሌሎች መልዕክቶችዎ ከዚያ ስልክ አይወጡም።",
          },
          {
            en: "[[Turn it off]] on the same page ends it at any time.",
            am: "በፈለጉ ጊዜ በዚያው ገጽ [[ያጥፉት]]ን ነክተው ማቆም ይችላሉ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "The till on a computer waits for the money too, but it does not speak.",
        am: "የኮምፒውተር የሽያጭ ገጽም ገንዘቡን ይጠብቃል፤ በድምጽ ግን አይናገርም።",
      },
      {
        en: "[[Payment check]] in [[Settings]] shows which phones read messages, and can stop one that is lost.",
        am: "[[ቅንብሮች]] ውስጥ [[የገባ ገንዘብ ማረጋገጫ]] መልዕክት የሚያነቡ ስልኮችን ያሳያል። የጠፋ ስልክ ካለ ከዚያ ያቁሙት።",
      },
    ],
    next: ["sell", "remind", "end-of-day"],
    words:
      "telebirr sms message bank transfer cbe birr fake false screenshot fraud arrived voice iphone ቴሌብር ኤስኤምኤስ መልዕክት ሐሰተኛ ማጭበርበር ፎቶ ድምጽ አይፎን",
  },
  {
    slug: "expenses",
    icon: "expenses",
    title: { en: "Write down expenses", am: "ወጪ መመዝገብ" },
    lead: {
      en: "Rent, wages, transport, tea. Write each one down and see where the money goes.",
      am: "ኪራይ፣ ደመወዝ፣ ትራንስፖርት፣ ሻይ። ሁሉንም ይመዝግቡ፤ ገንዘቡ የት እንደሚሄድ ያያሉ።",
    },
    who: "everyone",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Expenses]], and tap [[Add an expense]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ወጪዎች]]ን ከፍተው [[ወጪ ይመዝግቡ]]ን ይንኩ።",
          },
          {
            en: "Choose what the money was for.",
            am: "ገንዘቡ ለምን እንደወጣ ይምረጡ።",
          },
          {
            en: "Write how much. Choose the day and how it was paid.",
            am: "ምን ያህል እንደሆነ ይጻፉ። ቀኑንና የተከፈለበትን መንገድ ይምረጡ።",
            shot: "expense-form",
          },
          {
            en: "Tap [[Save expense]].",
            am: "[[ወጪውን ያስቀምጡ]]ን ይንኩ።",
          },
        ],
        careful: {
          en: "Goods you buy to sell are not an expense. Write them down as a ((buy-stock|purchase)).",
          am: "ለመሸጥ የገዙት ዕቃ ወጪ አይደለም። እንደ ((buy-stock|ግዢ)) ይመዝግቡት።",
        },
      },
      {
        title: { en: "Where the money went", am: "ገንዘቡ የት ሄደ" },
        points: [
          {
            en: "The owner and managers see every expense, what it was for and who paid.",
            am: "ባለቤቱና ስራ አስኪያጁ ወጪውን ሁሉ፣ ለምንና በማን እንደወጣ ያያሉ።",
            shot: "expense-where",
          },
          {
            en: "Other workers can write an expense down, and see only their own.",
            am: "ሌሎች ሰራተኞች ወጪ መመዝገብ ይችላሉ። የሚያዩት ግን የራሳቸውን ብቻ ነው።",
          },
          {
            en: "A mistake? Tap the expense, then [[Cancel this expense]]. It stays on the list, marked.",
            am: "ተሳስተዋል? ወጪውን፣ ከዚያ [[ይህን ወጪ ይሰርዙ]]ን ይንኩ። ምልክት ተደርጎበት ይቆያል።",
          },
        ],
      },
    ],
    next: ["end-of-day", "reports"],
    words: "cost spend rent salary wages transport electricity ኪራይ ደመወዝ መብራት ትራንስፖርት",
  },
  {
    slug: "end-of-day",
    icon: "count",
    title: { en: "Close the day", am: "የቀኑ መዝጊያ" },
    lead: {
      en: "Each evening, check that the drawer holds what it should.",
      am: "በየምሽቱ በመሳቢያው መኖር ያለበት ገንዘብ መኖሩን ያረጋግጡ።",
    },
    who: "manager",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[End of day]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የቀኑ መዝጊያ]]ን ይክፈቱ።",
          },
          {
            en: "Write the change that was [[In the drawer this morning]].",
            am: "[[ጠዋት በመሳቢያው የነበረ]] መልስ ገንዘብ ይጻፉ።",
          },
          {
            en: "Count the cash. Write it under [[Counted now]].",
            am: "ጥሬ ገንዘቡን ይቁጠሩ። [[አሁን የተቆጠረ]] ላይ ይጻፉ።",
            shot: "day-count",
          },
          {
            en: "Tap [[Save the count]]. Suqe says if it is right, short or over.",
            am: "[[ቆጠራውን ያስቀምጡ]]ን ይንኩ። ልክ መሆኑን፣ መጉደሉን ወይም መብለጡን ሱቄ ይነግርዎታል።",
            shot: "day-short",
          },
        ],
        tip: {
          en: "Below that, [[How did the day go?]] puts the whole day in one answer. It can come ((evening-message|on Telegram every evening)) too.",
          am: "ከዚያ በታች [[ቀኑ እንዴት ነበር?]] የቀኑን ውሎ በአንድ መልስ ይናገራል። ((evening-message|በየማታው በቴሌግራም)) ሊመጣም ይችላል።",
        },
      },
      {
        title: { en: "The goods too", am: "ዕቃውንም" },
        points: [
          {
            en: "The drawer tells about the money. For the goods, ((five-items|count five items)): the app picks them, and it takes two minutes.",
            am: "መሳቢያው ስለ ገንዘቡ ይናገራል። ለዕቃው ((five-items|5 ዕቃ ይቁጠሩ))፤ መተግበሪያው ይመርጣቸዋል፣ 2 ደቂቃ ይበቃል።",
          },
        ],
      },
      {
        title: { en: "What should be in the drawer", am: "በመሳቢያው መኖር ያለበት" },
        points: [
          {
            en: "The morning's change, plus cash sales, plus debts paid in cash.",
            am: "የጠዋቱ መልስ ገንዘብ፣ በጥሬ የተሸጠው፣ በጥሬ የተከፈለው ዱቤ ይደመራል።",
          },
          {
            en: "Less cash given back, cash paid to suppliers, and expenses paid in cash.",
            am: "የተመለሰ ገንዘብ፣ ለአቅራቢ የተከፈለና በጥሬ የወጣ ወጪ ይቀነሳል።",
          },
        ],
      },
      {
        title: { en: "It is short?", am: "ጎድሏል?" },
        points: [
          {
            en: "Look for an expense nobody wrote down, like tea or a porter. Write it down now.",
            am: "ያልተመዘገበ ወጪ ካለ ይፈልጉ፣ ለምሳሌ ሻይ ወይም ጫኝ። አሁን ይመዝግቡት።",
          },
          {
            en: "Look for a sale written as cash that was paid by telebirr.",
            am: "በቴሌብር ተከፍሎ በጥሬ የተመዘገበ ሽያጭ ካለ ይፈልጉ።",
          },
          {
            en: "Then count again. Suqe keeps every count with who made it.",
            am: "ከዚያ እንደገና ይቁጠሩ። ሱቄ ቆጠራውን ከቆጠረው ሰው ጋር ይይዛል።",
          },
        ],
      },
    ],
    next: ["five-items", "evening-message", "payment-check", "expenses"],
    words: "cash drawer count closing shortage till balance ካሽ መሳቢያ ጉድለት ቆጠራ ማታ",
  },
  {
    slug: "evening-message",
    icon: "moon",
    title: { en: "How the day went, every evening", am: "የቀኑን ውሎ በየማታው ማወቅ" },
    lead: {
      en: "One message on Telegram each evening: all is good, or where to look. Read it wherever you are.",
      am: "በየማታው አንድ መልዕክት በቴሌግራም ይመጣል፦ ሁሉም ልክ ነው፣ ወይም የት እንደሚመለከቱ። የትም ሆነው ያንብቡት።",
    },
    who: "manager",
    parts: [
      {
        title: { en: "Connect your Telegram, once", am: "ቴሌግራምዎን አንድ ጊዜ ማገናኘት" },
        steps: [
          {
            en: "Open [[More]], then [[Evening message]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የማታ መልዕክት]]ን ይክፈቱ።",
          },
          {
            en: "Tap [[Connect Telegram]], then [[Open Telegram]].",
            am: "[[ቴሌግራም ያገናኙ]]ን፣ ከዚያ [[ቴሌግራምን ይክፈቱ]]ን ይንኩ።",
            shot: "evening-connect",
          },
          {
            en: "Telegram opens. Press START there, at the bottom. The first message comes at once.",
            am: "ቴሌግራም ይከፈታል። እዚያ ከታች START የሚለውን ይንኩ። የመጀመሪያው መልዕክት ወዲያው ይመጣል።",
          },
        ],
        tip: {
          en: "No Telegram on this phone? Tap [[Is Telegram on another phone?]] and point the other phone's camera at the square that shows.",
          am: "በዚህ ስልክ ቴሌግራም የለም? [[ቴሌግራም ያለው በሌላ ስልክ ላይ ነው?]]ን ይንኩ። የሌላውን ስልክ ካሜራ ወደሚታየው ምልክት ያዙሩ።",
        },
      },
      {
        title: { en: "What it says", am: "መልዕክቱ ምን ይላል" },
        points: [
          {
            en: "The answer comes first: “All is good”, or how many things to look at.",
            am: "መልሱ ከላይ ነው፦ “ሁሉም ልክ ነው”፣ ወይም ስንት ነገር እንደሚመለከቱ።",
            shot: "evening-telegram",
          },
          {
            en: "It looks at the drawer, money by telebirr and the bank, cancelled sales, and goods ((count-stock|taken off the stock by hand)).",
            am: "የሚያየው መሳቢያውን፣ በቴሌብርና በባንክ የገባውን፣ የተሰረዙ ሽያጮችንና ((count-stock|በእጅ የተቀነሰ ዕቃን)) ነው።",
          },
          {
            en: "It looks at the shelf too, on a day when somebody ((five-items|counted five items)).",
            am: "((five-items|5 ዕቃ በተቆጠረበት)) ቀን መደርደሪያውንም ያያል።",
          },
          {
            en: "Did you buy something that day, and still sell it for less than it cost? It says ((price-warning|which price to look at)).",
            am: "በዚያ ቀን የገዙት ዕቃ ከገዙበት ባነሰ ዋጋ የሚሸጥ ከሆነ ((price-warning|የትኛውን ዋጋ እንደሚመለከቱ)) ይናገራል።",
          },
          {
            en: "A sale that you cancelled yourself, or goods that you took off, are left out. You know about those.",
            am: "እርስዎ ራስዎ የሰረዙት ሽያጭ ወይም የቀነሱት ዕቃ አይጠቀስም። እሱን ያውቁታል።",
          },
          {
            en: "“Not checked” is not a mistake: nobody has looked yet. ((payment-check|Check the payments)) and ((end-of-day|count the drawer)), and it can say that all is good.",
            am: "“ያልተረጋገጠ” ማለት ስህተት ማለት አይደለም፤ ገና ማንም አላየውም። ((payment-check|ክፍያዎቹን ያረጋግጡ))፤ ((end-of-day|መሳቢያውን ይቁጠሩ))። ከዚያ “ሁሉም ልክ ነው” ማለት ይችላል።",
          },
          {
            en: "Then the day in numbers: what was sold, how it was paid, what went out, and what is running out.",
            am: "ከዚያ የቀኑ ቁጥሮች ይከተላሉ፦ የተሸጠው፣ የተከፈለበት መንገድ፣ የወጣው፣ እያለቀ ያለው ዕቃ።",
          },
          {
            en: "At the end stands who waits for you: an online order, or a customer who says they paid.",
            am: "የሚጠብቅዎት ካለ መጨረሻ ላይ ነው፦ የኦንላይን ትዕዛዝ፣ ወይም “ከፍያለሁ” ያለ ደንበኛ።",
          },
        ],
      },
      {
        title: { en: "Look at what it found", am: "ያገኘውን መመልከት" },
        points: [
          {
            en: "Open [[Evening message]] in the app and tap a line. It takes you to what is behind it.",
            am: "በመተግበሪያው [[የማታ መልዕክት]]ን ከፍተው መስመሩን ይንኩ። ዝርዝሩ ይከፈታል።",
            shot: "evening-answer",
          },
          {
            en: "A cancelled sale says who cancelled it, when and why. So do goods taken off by hand.",
            am: "የተሰረዘ ሽያጭ ማን፣ መቼና ለምን እንደሰረዘው ያሳያል። በእጅ የተቀነሰ ዕቃም እንዲሁ ነው።",
          },
          {
            en: "“Look in Suqe” under the message opens the same page on the internet. Sign in there once.",
            am: "ከመልዕክቱ ስር ያለው “በሱቄ ይመልከቱ” ይህንኑ ገጽ በኢንተርኔት ይከፍታል። እዚያ አንድ ጊዜ ይግቡ።",
          },
        ],
        tip: {
          en: "Ask before you blame anybody. Most often it is an expense nobody wrote down, or a wrong count.",
          am: "ማንንም ከመውቀስዎ በፊት ይጠይቁ። ብዙ ጊዜ ያልተመዘገበ ወጪ ወይም የቆጠራ ስህተት ነው።",
        },
      },
      {
        title: { en: "When it comes, and to whom", am: "መቼና ለማን እንደሚመጣ" },
        points: [
          {
            en: "It comes at 8 in the evening. Change that under [[When it comes]]. Best after you close, when the drawer is counted.",
            am: "ማታ 2 ሰዓት ላይ ይመጣል። [[የሚመጣበት ሰዓት]] ላይ መቀየር ይችላሉ። ሱቁ ተዘግቶ መሳቢያው ከተቆጠረ በኋላ ይሻላል።",
            shot: "evening-when",
          },
          {
            en: "Want to know before that? Write anything to the bot, and it says how today is going.",
            am: "ከዚያ በፊት ማወቅ ይፈልጋሉ? ለቦቱ ማንኛውንም ነገር ይጻፉ፤ የዛሬውን ይነግርዎታል።",
          },
          {
            en: "Was the drawer or the shelf counted after the message? Then one more tells you how it came out.",
            am: "መሳቢያው ወይም 5ቱ ዕቃዎች ከመልዕክቱ በኋላ ከተቆጠሩ፣ ውጤቱ በሌላ መልዕክት ይመጣል።",
          },
          {
            en: "A manager can connect their own Telegram. The owner sees them under [[Who else gets it]], and can stop it.",
            am: "ስራ አስኪያጅም የራሱን ቴሌግራም ማገናኘት ይችላል። ባለቤቱ [[ሌሎች የሚደርሳቸው]] ላይ ያያል፤ ማቆምም ይችላል።",
          },
          {
            en: "To stop yours, turn off [[Send it every evening]], or write /stop to the bot.",
            am: "የእርስዎን ለማቆም [[በየማታው ይላክ]]ን ያጥፉ፣ ወይም ለቦቱ /stop ብለው ይጻፉ።",
          },
          {
            en: "Nothing happened for three evenings? Then it rests, until something is sold again.",
            am: "ለሦስት ማታ ምንም ካልነበረ መልዕክቱ ያርፋል። ሽያጭ ሲኖር እንደገና ይመጣል።",
          },
        ],
      },
      {
        title: { en: "What goes through Telegram", am: "በቴሌግራም የሚያልፈው" },
        points: [
          {
            en: "The name of the shop and its branches, the day's sums, and goods by their names. No customer and no worker is named.",
            am: "የሱቁና የቅርንጫፎቹ ስም፣ የቀኑ ሂሳብና የዕቃዎች ስም። የደንበኛ ወይም የሰራተኛ ስም አይጠቀስም።",
          },
          {
            en: "Telegram keeps it like your other messages. Whoever opens your Telegram can read it.",
            am: "ቴሌግራም እንደ ሌሎች መልዕክቶችዎ ያስቀምጠዋል። ቴሌግራምዎን የከፈተ ሰው ሊያነበው ይችላል።",
          },
          {
            en: "On some days Telegram may not open in Ethiopia. The same answer is always in the app.",
            am: "ቴሌግራም በኢትዮጵያ የማይከፈትበት ቀን ሊኖር ይችላል። ያው መልስ ሁልጊዜ በመተግበሪያው ውስጥ አለ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "[[Evening message]] is in the menu. [[Connect Telegram]] shows a square: point your phone's camera at it, and press START.",
        am: "[[የማታ መልዕክት]] በዝርዝሩ ውስጥ ነው። [[ቴሌግራም ያገናኙ]] ምልክት ያሳያል፦ የስልክዎን ካሜራ ወደ እሱ አዙረው START ይንኩ።",
      },
    ],
    next: ["five-items", "end-of-day", "payment-check"],
    words:
      "telegram bot evening night message all good wrong look drawer short cancelled away travel abroad trust ቴሌግራም ቦት ማታ ምሽት ውሎ መልዕክት ጉድለት ርቀው እምነት",
  },
  {
    slug: "reports",
    icon: "reports",
    title: { en: "See sales and profit", am: "ሽያጭና ትርፍ ማየት" },
    lead: {
      en: "What you sold, what you earned, and what sells the most.",
      am: "ምን እንደሸጡ፣ ምን እንዳተረፉ፣ የትኛው ዕቃ በብዛት እንደሚሸጥ።",
    },
    who: "manager",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Reports]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ሪፖርቶች]]ን ይክፈቱ።",
          },
          {
            en: "Choose the days, like [[Today]] or [[This month]].",
            am: "ጊዜውን ይምረጡ፣ ለምሳሌ [[ዛሬ]] ወይም [[ይህ ወር]]።",
            shot: "report",
          },
        ],
      },
      {
        title: { en: "What the figures mean", am: "ቁጥሮቹ ምን ማለት ናቸው" },
        points: [
          {
            en: "[[Sold]]: everything you sold in those days.",
            am: "[[ተሸጧል]]፦ በእነዚያ ቀናት የሸጡት ሁሉ።",
          },
          {
            en: "[[Profit]]: what you sold, less what those goods cost you.",
            am: "[[ትርፍ]]፦ ከሸጡት ላይ የዕቃዎቹ ግዢ ዋጋ ሲቀነስ።",
          },
          {
            en: "[[Profit after expenses]]: what is left once rent, wages and the rest are paid.",
            am: "[[ከወጪ በኋላ ያለ ትርፍ]]፦ ኪራይ፣ ደመወዝና ሌላው ሲከፈል የሚተርፈው።",
          },
          {
            en: "[[Sold the most]]: what you should never run out of.",
            am: "[[በብዛት የተሸጡ]]፦ ማለቅ የሌለባቸው ዕቃዎች።",
          },
          {
            en: "[[Stock now]]: what the goods on your shelves are worth.",
            am: "[[ያለው ክምችት]]፦ በመደርደሪያ ላይ ያለው ዕቃ ዋጋ።",
          },
        ],
        careful: {
          en: "An item with no cost looks like pure profit. Write the cost of everything you sell.",
          am: "ወጪው ያልተጻፈ ዕቃ ሙሉ በሙሉ ትርፍ ይመስላል። የሚሸጡትን ሁሉ ወጪ ይጻፉ።",
        },
      },
    ],
    computer: [
      {
        en: "On a computer, [[Export CSV]] in [[Reports]] gives you files for Excel or your accountant.",
        am: "በኮምፒውተር [[ሪፖርቶች]] ውስጥ [[CSV ያውርዱ]] ለኤክሴል ወይም ለሂሳብ ሰራተኛዎ ፋይል ይሰጥዎታል።",
      },
    ],
    next: ["end-of-day", "expenses"],
    words: "report profit loss sales best seller income statistics ገቢ ትርፍና ኪሳራ ስታትስቲክስ",
  },
];
