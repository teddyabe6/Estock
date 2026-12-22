import type { Topic } from "./types";

/** Who buys on credit, who owes, and what the shop owes. */
export const credit: Topic[] = [
  {
    slug: "customers",
    icon: "customers",
    title: { en: "Save your customers", am: "ደንበኞችን መመዝገብ" },
    lead: {
      en: "Save the people who buy on credit or come back often. Then you know who owes you what.",
      am: "በዱቤ የሚገዙትንና ደጋግመው የሚመጡትን ያስገቡ። ማን ምን ያህል ዕዳ እንዳለበት ያውቃሉ።",
    },
    who: "sells",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Customers]], and tap [[Add]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ደንበኞች]]ን ከፍተው [[ይጨምሩ]]ን ይንኩ።",
          },
          {
            en: "Write their name and phone number.",
            am: "ስማቸውንና ስልክ ቁጥራቸውን ይጻፉ።",
            shot: "customer-form",
          },
          {
            en: "Tap [[Add this customer]].",
            am: "[[ይህን ደንበኛ ይጨምሩ]]ን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "Open a customer", am: "የደንበኛ ገጽ" },
        points: [
          {
            en: "Tap a customer to see what they owe and what they bought.",
            am: "ያለባቸውን ዕዳና የገዙትን ለማየት ደንበኛውን ይንኩ።",
            shot: "customer-page",
          },
          {
            en: "Tap their number to call them.",
            am: "ለመደወል ስልክ ቁጥራቸውን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "The most they may owe", am: "ከፍተኛው የዕዳ ገደብ" },
        intro: { en: "For the owner.", am: "ለባለቤቱ።" },
        points: [
          {
            en: "Open the customer, tap the pencil, then [[More details]]. Write [[The most they may owe]].",
            am: "ደንበኛውን ከፍተው እርሳሱን፣ ከዚያ [[ተጨማሪ ዝርዝር]]ን ይንኩ። [[ከፍተኛው የዕዳ ገደብ]] ላይ ይጻፉ።",
          },
          {
            en: "Choose what happens past it: Suqe warns, a manager must allow it, or the sale stops.",
            am: "ገደቡ ሲያልፍ የሚሆነውን ይምረጡ፦ ማስጠንቀቂያ፣ የስራ አስኪያጅ ፈቃድ ወይም ሽያጩን ማቆም።",
          },
        ],
      },
    ],
    next: ["sell-on-credit", "collect-credit"],
    words: "client buyer contact credit limit phone ደንበኛ ገደብ ስልክ",
  },
  {
    slug: "sell-on-credit",
    icon: "credit",
    title: { en: "Sell on credit", am: "በዱቤ መሸጥ" },
    lead: {
      en: "The customer takes the goods now and pays later. Suqe keeps the debt.",
      am: "ደንበኛው ዕቃውን አሁን ወስዶ በኋላ ይከፍላል። ዕዳውን ሱቄ ይይዛል።",
    },
    who: "sells",
    parts: [
      {
        steps: [
          {
            en: "Tap [[Sales]] and add the items, as for any sale.",
            am: "[[ሽያጭ]]ን ነክተው እንደ ማንኛውም ሽያጭ ዕቃዎቹን ይጨምሩ።",
          },
          {
            en: "Under [[Received]], write what they pay now. If nothing, write 0.",
            am: "[[የተቀበሉት]] ላይ አሁን የሚከፍሉትን ይጻፉ። ምንም ካልከፈሉ 0 ይጻፉ።",
          },
          {
            en: "Tap [[Choose]] and pick the customer. Credit needs a name.",
            am: "[[ይምረጡ]]ን ነክተው ደንበኛውን ይምረጡ። ዱቤ ስም ይፈልጋል።",
          },
          {
            en: "Under [[Payment due]], choose when they will pay.",
            am: "[[የመክፈያ ቀን]] ላይ መቼ እንደሚከፍሉ ይምረጡ።",
            shot: "credit-sale",
          },
          {
            en: "Tap [[Complete sale]]. What is left becomes their debt.",
            am: "[[ሽያጩን ይጨርሱ]]ን ይንኩ። ቀሪው ዕዳቸው ይሆናል።",
          },
        ],
        tip: {
          en: "Suqe reminds you and your workers when the day comes. It sends nothing to the customer.",
          am: "ቀኑ ሲደርስ ሱቄ እርስዎንና ሰራተኞችዎን ያስታውሳል። ለደንበኛው ምንም አይልክም።",
        },
      },
    ],
    next: ["collect-credit", "customers"],
    words: "debt loan pay later due date owe ዕዳ ብድር በኋላ መክፈል",
  },
  {
    slug: "collect-credit",
    icon: "credit",
    title: { en: "Collect what you are owed", am: "ዱቤ መሰብሰብ" },
    lead: {
      en: "See who is late, write down what they pay, and keep what they promised.",
      am: "ማን እንደዘገየ ይመልከቱ፣ የከፈሉትን ይመዝግቡ፣ ቃል የገቡትንም ያስቀምጡ።",
    },
    who: "sells",
    parts: [
      {
        title: { en: "See who owes you", am: "ዕዳ ያለባቸውን ማየት" },
        points: [
          {
            en: "On [[Home]], tap [[Customers owe you]]. Or open [[More]], then [[Receivables]].",
            am: "[[መነሻ]] ላይ [[ደንበኞች ያለባቸው]]ን ይንኩ። ወይም [[ተጨማሪ]] ውስጥ [[የሚሰበሰብ ዱቤ]]ን ይክፈቱ።",
          },
          {
            en: "[[Overdue]] shows only those who are late.",
            am: "[[ጊዜው ያለፈ]] የዘገዩትን ብቻ ያሳያል።",
            shot: "credit-list",
          },
        ],
      },
      {
        title: { en: "They pay", am: "ሲከፍሉ" },
        steps: [
          {
            en: "Tap the customer, then [[Take a payment]].",
            am: "ደንበኛውን፣ ከዚያ [[ክፍያ ይቀበሉ]]ን ይንኩ።",
          },
          {
            en: "Write how much. [[All of it]] fills in the whole debt.",
            am: "ምን ያህል እንደሆነ ይጻፉ። [[ሙሉውን]] ጠቅላላ ዕዳውን ይሞላል።",
          },
          {
            en: "Choose how it came: cash, telebirr or the bank.",
            am: "በምን እንደመጣ ይምረጡ፦ በጥሬ፣ በቴሌብር ወይም በባንክ።",
            shot: "credit-pay",
          },
          {
            en: "Tap the button at the bottom. What is left is worked out for you.",
            am: "ከታች ያለውን ቁልፍ ይንኩ። ቀሪው ራሱ ይሰላል።",
          },
        ],
        tip: {
          en: "A wrong payment? Tap [[Undo]] beside it and write why. It goes back on the debt.",
          am: "ክፍያው ስህተት ነው? ከጎኑ [[ይቀልብሱ]]ን ነክተው ምክንያቱን ይጻፉ። ዕዳው ላይ ይመለሳል።",
        },
      },
      {
        title: { en: "They need more time", am: "ተጨማሪ ጊዜ ሲጠይቁ" },
        points: [
          {
            en: "You called them? Tap [[Log a call]] and write what they promised.",
            am: "ደውለውላቸዋል? [[ጥሪ ይመዝግቡ]]ን ነክተው ቃል የገቡትን ይጻፉ።",
          },
          {
            en: "The owner or a manager can tap [[Change the date]].",
            am: "ባለቤቱ ወይም ስራ አስኪያጁ [[ቀኑን ይቀይሩ]]ን መንካት ይችላሉ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "On a computer, open [[Credit]] and tap [[Export CSV]] for a list you can open in Excel.",
        am: "በኮምፒውተር [[ዱቤ]]ን ከፍተው [[CSV ያውርዱ]]ን ይንኩ። ዝርዝሩ በኤክሴል ይከፈታል።",
      },
    ],
    next: ["sell-on-credit", "owe-suppliers"],
    words: "debt receivable overdue late payment remind follow up ዕዳ መክፈል የዘገየ ማስታወሻ",
  },
  {
    slug: "owe-suppliers",
    icon: "purchases",
    title: { en: "What you owe suppliers", am: "ለአቅራቢ ያለብዎት ዕዳ" },
    lead: {
      en: "When you buy and do not pay for all of it, Suqe keeps the rest here.",
      am: "ዕቃ ገዝተው ሙሉውን ካልከፈሉ፣ ቀሪውን ሱቄ እዚህ ይይዛል።",
    },
    who: "manager",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Suppliers]], and tap the supplier.",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[አቅራቢዎች]]ን ከፍተው አቅራቢውን ይንኩ።",
            shot: "supplier",
          },
          {
            en: "Under [[What you owe them]], tap the purchase you are paying for.",
            am: "[[ያለብዎት ዕዳ]] ስር የሚከፍሉበትን ግዢ ይንኩ።",
          },
          {
            en: "Tap [[Pay them]], then write how much and how you paid.",
            am: "[[ይክፈሏቸው]]ን ይንኩ። ከዚያ ምን ያህል፣ በምን እንደከፈሉ ይጻፉ።",
          },
        ],
        tip: {
          en: "[[You owe suppliers]] on [[Home]] shows the total for all of them.",
          am: "[[መነሻ]] ላይ ያለው [[ለአቅራቢዎች ያለብዎ]] የሁሉንም ድምር ያሳያል።",
        },
      },
    ],
    next: ["buy-stock", "collect-credit"],
    words: "payable supplier debt vendor pay ዕዳ አቅራቢ መክፈል",
  },
];
