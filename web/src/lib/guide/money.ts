import type { Topic } from "./types";

/** Where the money went, what is in the drawer, and what is earned. */
export const money: Topic[] = [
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
    next: ["expenses", "reports"],
    words: "cash drawer count closing shortage till balance ካሽ መሳቢያ ጉድለት ቆጠራ ማታ",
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
