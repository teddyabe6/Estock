import type { Topic } from "./types";

/** The till, receipts, goods that come back, and days without internet. */
export const selling: Topic[] = [
  {
    slug: "sell",
    icon: "cash",
    title: { en: "Sell", am: "መሸጥ" },
    lead: {
      en: "Find the item, take the money, done. The stock goes down by itself.",
      am: "ዕቃውን ይፈልጉ፣ ገንዘቡን ይቀበሉ፣ አለቀ። ክምችቱ ራሱ ይቀንሳል።",
    },
    who: "sells",
    parts: [
      {
        title: { en: "A cash sale", am: "በጥሬ ገንዘብ መሸጥ" },
        steps: [
          {
            en: "Tap [[Sales]] at the bottom.",
            am: "ከታች [[ሽያጭ]]ን ይንኩ።",
          },
          {
            en: "Write part of the item's name and tap it. With a barcode scanner, just scan.",
            am: "የዕቃውን ስም ከፊል ጽፈው ዕቃውን ይንኩ። የባርኮድ ማንበቢያ ካለዎት ያንብቡት።",
            shot: "sell-search",
          },
          {
            en: "Tap + for one more of the same. Add the other items the same way.",
            am: "ከአንዱ ተጨማሪ ለመጨመር +ን ይንኩ። ሌሎች ዕቃዎችንም እንዲሁ ይጨምሩ።",
          },
          {
            en: "Tap the birr the customer gave you, or write it under [[Received]]. Suqe shows the change.",
            am: "ደንበኛው የሰጠዎትን ብር ይንኩ፣ ወይም [[የተቀበሉት]] ላይ ይጻፉ። ሱቄ መልሱን ያሳያል።",
            shot: "sell-change",
          },
          {
            en: "Tap [[Complete sale]].",
            am: "[[ሽያጩን ይጨርሱ]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "You need not choose a customer for a cash sale. It goes to the [[Walk-in customer]].",
          am: "በጥሬ ገንዘብ ሲሸጡ ደንበኛ መምረጥ አያስፈልግም። ሽያጩ [[አላፊ ደንበኛ]] ላይ ይመዘገባል።",
        },
      },
      {
        title: { en: "Paid by telebirr or through the bank", am: "በቴሌብር ወይም በባንክ ሲከፈል" },
        points: [
          {
            en: "Under [[Payment]], choose how the customer pays.",
            am: "[[ክፍያ]] ላይ ደንበኛው በምን እንደሚከፍል ይምረጡ።",
          },
          {
            en: "Check that the money reached your account before the goods go. Suqe can ((payment-check|wait for the money)) for you.",
            am: "ዕቃው ከመውጣቱ በፊት ገንዘቡ ሂሳብዎ መግባቱን ያረጋግጡ። ሱቄ ((payment-check|ገንዘቡን ሊጠብቅልዎት)) ይችላል።",
          },
        ],
      },
      {
        title: { en: "Part cash, part telebirr", am: "ከፊል በጥሬ፣ ከፊል በቴሌብር" },
        steps: [
          {
            en: "Tap [[Split the payment]].",
            am: "[[ክፍያውን ይከፋፍሉ]]ን ይንኩ።",
          },
          {
            en: "Write the cash you received. The rest moves to telebirr by itself.",
            am: "በጥሬ የተቀበሉትን ይጻፉ። ቀሪው ራሱ ወደ ቴሌብር ይሄዳል።",
            shot: "sell-split",
          },
          {
            en: "Tap [[Complete sale]].",
            am: "[[ሽያጩን ይጨርሱ]]ን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "Good to know", am: "ማወቅ ያለብዎት" },
        points: [
          {
            en: "With more than one branch, the line at the top says where you sell from. Tap [[Change]] to choose another.",
            am: "ከአንድ በላይ ቅርንጫፍ ካለዎት፣ ከየት እንደሚሸጡ ከላይ ይታያል። ለመቀየር [[ይቀይሩ]]ን ይንኩ።",
          },
          {
            en: "Suqe can show what goes with an item, so you can offer it. The owner turns this on in [[Shop details]].",
            am: "ሱቄ ከዕቃው ጋር የሚሄደውን ሊያሳይዎ ይችላል። ባለቤቱ ይህን በ[[የሱቅ መረጃ]] ውስጥ ያበራል።",
          },
        ],
      },
    ],
    next: ["sell-on-credit", "receipts", "packs", "offline"],
    words: "sale till cashier cash telebirr cbe bank change barcode split pay ጥሬ ገንዘብ ቴሌብር መልስ ክፍያ ካሸር",
  },
  {
    slug: "receipts",
    icon: "sales",
    title: { en: "Receipts, returns and mistakes", am: "ደረሰኝ፣ ተመላሽና ስህተት" },
    lead: {
      en: "Every sale is kept. Find one to send its receipt, take goods back or cancel it.",
      am: "ሽያጭ ሁሉ ይቀመጣል። ደረሰኙን ለመላክ፣ ዕቃ ለመመለስ ወይም ለመሰረዝ ይፈልጉት።",
    },
    who: "sells",
    parts: [
      {
        title: { en: "Find a sale and send its receipt", am: "ሽያጭ መፈለግና ደረሰኙን መላክ" },
        steps: [
          {
            en: "Open [[More]], then [[Sales]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ሽያጭ]]ን ይክፈቱ።",
          },
          {
            en: "Search by the customer or the sale number, then tap the sale.",
            am: "በደንበኛው ስም ወይም በሽያጩ ቁጥር ፈልገው ሽያጩን ይንኩ።",
            shot: "sales-list",
          },
          {
            en: "Tap the two pages at the top to copy the receipt. Then paste it into Telegram or an SMS.",
            am: "ደረሰኙን ለመቅዳት ከላይ ያሉትን ሁለት ገጾች ይንኩ። ከዚያ በቴሌግራም ወይም በኤስኤምኤስ ይለጥፉት።",
            shot: "receipt",
          },
        ],
        careful: {
          en: "This receipt says what was sold. It is not a tax receipt.",
          am: "ይህ ደረሰኝ የተሸጠውን ያሳያል። የግብር ደረሰኝ አይደለም።",
        },
      },
      {
        title: { en: "A customer brings something back", am: "ደንበኛ ዕቃ ሲመልስ" },
        intro: {
          en: "For the owner and managers.",
          am: "ለባለቤትና ለስራ አስኪያጅ።",
        },
        steps: [
          {
            en: "Open the sale and tap [[Take goods back]].",
            am: "ሽያጩን ከፍተው [[ዕቃ መልሰው ይቀበሉ]]ን ይንኩ።",
          },
          {
            en: "Write how many are coming back.",
            am: "ስንት እንደተመለሰ ይጻፉ።",
          },
          {
            en: "Is it broken? Turn off [[Fit to sell again]], and it counts as a loss.",
            am: "ተበላሽቷል? [[ዳግም ለሽያጭ ይሆናል]]ን ያጥፉ። እንደ ኪሳራ ይመዘገባል።",
          },
          {
            en: "Write why, then tap the button at the bottom.",
            am: "ምክንያቱን ጽፈው ከታች ያለውን ቁልፍ ይንኩ።",
            shot: "return",
          },
        ],
        tip: {
          en: "If the customer still owes for that sale, the debt goes down first. Only the rest is given back.",
          am: "ደንበኛው የዚያ ሽያጭ ዕዳ ካለበት መጀመሪያ ዕዳው ይቀነሳል። የተረፈው ብቻ ይመለሳል።",
        },
      },
      {
        title: { en: "The whole sale was a mistake", am: "ሽያጩ በሙሉ ስህተት ከሆነ" },
        points: [
          {
            en: "Open the sale, tap [[Void this sale]] and write why.",
            am: "ሽያጩን ከፍተው [[ይህን ሽያጭ ይሰርዙ]]ን ይንኩ። ምክንያቱን ይጻፉ።",
          },
          {
            en: "The goods go back on the shelf. The sale stays on record, marked as cancelled.",
            am: "ዕቃዎቹ ወደ መደርደሪያ ይመለሳሉ። ሽያጩ እንደተሰረዘ ተጽፎ ይቀመጣል።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "To print one, open the sale on a computer and choose [[Print receipt]].",
        am: "ለማተም ሽያጩን በኮምፒውተር ከፍተው [[ደረሰኝ ያትሙ]]ን ይምረጡ።",
      },
    ],
    next: ["sell", "collect-credit"],
    words: "refund return void cancel print receipt invoice wrong ደረሰኝ መመለስ መሰረዝ ማተም ስህተት",
  },
  {
    slug: "offline",
    icon: "offline",
    title: { en: "Sell without internet", am: "ያለ ኢንተርኔት መሸጥ" },
    lead: {
      en: "Keep selling. Suqe saves each sale on the phone and sends it later.",
      am: "መሸጥ ይቀጥሉ። ሱቄ ሽያጩን በስልኩ ላይ አስቀምጦ በኋላ ይልከዋል።",
    },
    who: "sells",
    parts: [
      {
        title: { en: "While there is no internet", am: "ኢንተርኔት በሌለበት ጊዜ" },
        points: [
          {
            en: "Sell as usual. A line at the top counts the sales that are waiting.",
            am: "እንደተለመደው ይሽጡ። ከላይ ያለው መስመር የሚጠብቁትን ሽያጮች ይቆጥራል።",
            shot: "offline-line",
          },
          {
            en: "You can also look up goods, prices and customers.",
            am: "ዕቃ፣ ዋጋና ደንበኛ መፈለግም ይችላሉ።",
          },
          {
            en: "Purchases, counts, payments on credit, reports and the online shop need the internet.",
            am: "ግዢ፣ ቆጠራ፣ የዱቤ ክፍያ፣ ሪፖርትና ኦንላይን ሱቅ ኢንተርኔት ይፈልጋሉ።",
          },
        ],
      },
      {
        title: { en: "When it comes back", am: "ኢንተርኔት ሲመለስ" },
        points: [
          {
            en: "Open Suqe. The sales are sent by themselves.",
            am: "ሱቄን ይክፈቱ። ሽያጮቹ ራሳቸው ይላካሉ።",
          },
          {
            en: "To see what is still waiting, open [[More]], then [[Waiting to sync]].",
            am: "ገና የሚጠብቁትን ለማየት [[ተጨማሪ]]ን፣ ከዚያ [[ለመላክ የሚጠብቁ]]ን ይክፈቱ።",
            shot: "offline-waiting",
          },
          {
            en: "Under [[Needs your attention]] are sales that were not accepted. Perhaps another branch sold the last one.",
            am: "[[የእርስዎን ትኩረት የሚሹ]] ስር ተቀባይነት ያላገኙ ሽያጮች አሉ። ምናልባት የመጨረሻው ዕቃ ቀድሞ ተሽጦ ይሆናል።",
          },
          {
            en: "Put right what it says, then tap [[Try again]]. Tap [[Discard]] only if the sale never happened.",
            am: "የተባለውን አስተካክለው [[እንደገና ይሞክሩ]]ን ይንኩ። [[ይጣል]]ን የሚነኩት ሽያጩ ካልተደረገ ብቻ ነው።",
          },
        ],
        careful: {
          en: "Do not remove the app while sales are waiting. They are only on that phone.",
          am: "የሚጠብቁ ሽያጮች እያሉ መተግበሪያውን አያጥፉት። ያሉት በዚያ ስልክ ላይ ብቻ ነው።",
        },
      },
    ],
    next: ["sell", "stay-safe"],
    words: "offline no network connection sync wifi data ኔትወርክ ዳታ ግንኙነት አልተላከም",
  },
];
