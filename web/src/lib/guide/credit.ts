import type { Topic } from "./types";

/** Who buys on credit, who owes, how they are reminded, and what the shop owes. */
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
          {
            en: "On the same page you take a payment, ((remind|send a reminder)) or write an ((old-debts|old debt)).",
            am: "በዚያው ገጽ ክፍያ ይቀበላሉ፣ ((remind|መልዕክት ይልካሉ))፣ ((old-debts|የቆየ ዱቤ)) ይጽፋሉ።",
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
    next: ["old-debts", "sell-on-credit", "remind"],
    words: "client buyer contact credit limit phone ደንበኛ ገደብ ስልክ",
  },
  {
    slug: "old-debts",
    icon: "customers",
    title: { en: "Copy your credit notebook", am: "የዱቤ ደብተርዎን መገልበጥ" },
    lead: {
      en: "Write in Suqe what people already owe you. After that, nobody is forgotten.",
      am: "ሰዎች ቀድሞ ያለባቸውን ዕዳ ወደ ሱቄ ይገልብጡ። ከዚያ በኋላ ማንም አይረሳም።",
    },
    who: "sells",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Receivables]], and tap [[Write an old debt]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የሚሰበሰብ ዱቤ]]ን ከፍተው [[የቆየ ዱቤ ይጻፉ]]ን ይንኩ።",
          },
          {
            en: "Choose the customer. A new one is added on the same page.",
            am: "ደንበኛውን ይምረጡ። አዲስ ከሆነ እዚያው ይጨምሩ።",
          },
          {
            en: "Write how much is left to pay. [[What for]] helps both of you remember.",
            am: "ያልተከፈለውን ይጻፉ። [[ለምን]] ላይ የወሰዱትን ይጻፉ፤ ሁለታችሁንም ያስታውሳል።",
            shot: "old-debt",
          },
          {
            en: "Choose when they took it and when they will pay. Then tap [[Save]].",
            am: "የወሰዱበትንና የሚከፍሉበትን ቀን ይምረጡ። ከዚያ [[ያስቀምጡ]]ን ይንኩ።",
          },
          {
            en: "Tap [[One more]] for the next line of the notebook.",
            am: "ለሚቀጥለው የደብተሩ መስመር [[ሌላ ይጨምሩ]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "Wrote it on the wrong customer? Open that debt and tap [[Take it back]]. After one hour, only the owner can.",
          am: "በሌላ ሰው ስም ጻፉት? ዱቤውን ከፍተው [[ይሰርዙት]]ን ይንኩ። ከአንድ ሰዓት በኋላ የሚችለው ባለቤቱ ብቻ ነው።",
        },
        careful: {
          en: "Selling on credit today? ((sell-on-credit|Do it at the till)), so the goods come off your stock too.",
          am: "ዛሬ በዱቤ የሚሸጡ ከሆነ ((sell-on-credit|በሽያጭ ገጹ ይሽጡ))። ዕቃው ከክምችትዎም ይቀነሳል።",
        },
      },
    ],
    next: ["remind", "collect-credit"],
    words: "notebook book paper old debts before start copy ደብተር ወረቀት የቆየ ዕዳ ማስገባት መጻፍ",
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
          en: "Then tap [[Write to them]], and the customer has it in writing. When the day comes, Suqe reminds you.",
          am: "ከዚያ [[መልዕክት ይላኩላቸው]]ን ይንኩ፤ ደንበኛው የወሰዱትን በጽሑፍ ያገኛሉ። ቀኑ ሲደርስ ሱቄ እርስዎን ያስታውሳል።",
        },
      },
    ],
    next: ["remind", "collect-credit"],
    words: "debt loan pay later due date owe ዕዳ ብድር በኋላ መክፈል",
  },
  {
    slug: "remind",
    icon: "message",
    title: { en: "Remind a customer", am: "ደንበኛን ማስታወስ" },
    lead: {
      en: "Send a polite message with a link. The customer sees what they took, what they paid and what is left.",
      am: "ሊንክ ያለው ትሁት መልዕክት ይላኩ። ደንበኛው የወሰዱትን፣ የከፈሉትንና የቀረውን ያያሉ።",
    },
    who: "sells",
    parts: [
      {
        title: { en: "Send the message", am: "መልዕክቱን መላክ" },
        steps: [
          {
            en: "Open the customer and tap [[Send a reminder]].",
            am: "ደንበኛውን ከፍተው [[በመልዕክት ያስታውሷቸው]]ን ይንኩ።",
          },
          {
            en: "Read what it says. Choose Amharic or English.",
            am: "የተጻፈውን ያንብቡ። አማርኛ ወይም English ይምረጡ።",
            shot: "remind-message",
          },
          {
            en: "Tap [[SMS]] or [[Telegram]]. The message opens there, already written.",
            am: "[[ኤስኤምኤስ]] ወይም [[ቴሌግራም]]ን ይንኩ። መልዕክቱ ተጽፎ እዚያ ይከፈታል።",
          },
          {
            en: "Send it from there. It goes from your own number: Suqe sends nothing to your customers.",
            am: "ከዚያ ራስዎ ይላኩት። የሚሄደው ከእርስዎ ቁጥር ነው፤ ሱቄ ለደንበኞችዎ ምንም አይልክም።",
          },
        ],
        tip: {
          en: "Tap [[Change the words]] to end it your own way. The owner can keep those words for every message.",
          am: "መጨረሻውን በራስዎ ቃላት ለመጻፍ [[ቃላቱን ይቀይሩ]]ን ይንኩ። ባለቤቱ ለሁልጊዜ ሊያስቀምጧቸው ይችላሉ።",
        },
      },
      {
        title: { en: "What the customer sees", am: "ደንበኛው የሚያዩት" },
        points: [
          {
            en: "The link opens on any phone. They need no app and no password.",
            am: "ሊንኩ በማንኛውም ስልክ ይከፈታል። መተግበሪያም ሆነ የይለፍ ቃል አያስፈልግም።",
            shot: "their-page",
          },
          {
            en: "It is always up to date: a payment shows there as soon as you write it down.",
            am: "ገጹ ሁልጊዜ የአሁኑን ያሳያል፦ ክፍያ እንደመዘገቡ እዚያም ይታያል።",
          },
          {
            en: "Only somebody who has the link can open it. Sent it to the wrong person? Open the customer and tap [[Close this link]].",
            am: "የሚከፍተው ሊንኩ ያለው ሰው ብቻ ነው። ለሌላ ሰው ላኩት? ደንበኛውን ከፍተው [[ሊንኩን ይዝጉ]]ን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "Say where to pay, once", am: "የሚከፍሉበትን አንድ ጊዜ መጻፍ" },
        intro: { en: "For the owner.", am: "ለባለቤቱ።" },
        steps: [
          {
            en: "Open [[More]], then [[Where customers pay]], and tap [[Add an account]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ደንበኞች የሚከፍሉበት]]ን ከፍተው [[ሂሳብ ይጨምሩ]]ን ይንኩ።",
          },
          {
            en: "Choose telebirr or your bank. Write the number, and whose name it is in.",
            am: "ቴሌብርን ወይም ባንክዎን ይምረጡ። ቁጥሩንና የሂሳቡን ባለቤት ስም ይጻፉ።",
            shot: "pay-to",
          },
          {
            en: "Tap [[Save]]. It shows on every customer's page, with a button to copy the number.",
            am: "[[ያስቀምጡ]]ን ይንኩ። በሁሉም ደንበኞች ገጽ ላይ ይታያል፤ ቁጥሩን መቅዳት ይችላሉ።",
          },
        ],
        careful: {
          en: "Read the number once more before you save. The money goes where it says.",
          am: "ከማስቀመጥዎ በፊት ቁጥሩን እንደገና ያንብቡ። ገንዘቡ የሚሄደው ወደዚያ ነው።",
        },
      },
      {
        title: { en: "They paid by telebirr or the bank", am: "በቴሌብር ወይም በባንክ ሲከፍሉ" },
        points: [
          {
            en: "On their page they tap “I have paid” and write the payment number.",
            am: "ገጻቸው ላይ “ከፍያለሁ”ን ነክተው የክፍያ ቁጥሩን ይጽፋሉ።",
          },
          {
            en: "You see it on the customer, and at the top of [[Receivables]]. Look in your account, then tap [[It came]] or [[It did not come]].",
            am: "ደንበኛው ላይና [[የሚሰበሰብ ዱቤ]] ላይ ያዩታል። የባንክ ሂሳብዎን አይተው [[ገብቷል]] ወይም [[አልገባም]] ይበሉ።",
            shot: "debt-claim",
          },
          {
            en: "With the ((payment-check|payment check)) on, Suqe finds the money itself and takes it off what they owe.",
            am: "((payment-check|የገባ ገንዘብ ማረጋገጫ)) ከበራ፣ ሱቄ ገንዘቡን ራሱ አግኝቶ ከዕዳቸው ይቀንሳል።",
          },
          {
            en: "After a payment, tap [[Thank them]]. The message says what came and what is left.",
            am: "ከክፍያ በኋላ [[ያመስግኗቸው]]ን ይንኩ። መልዕክቱ የገባውንና የቀረውን ይናገራል።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "On a computer, open the customer in [[Customers & suppliers]]. Your accounts are in [[Settings]], under [[Where customers pay]].",
        am: "በኮምፒውተር ደንበኛውን [[ደንበኞችና አቅራቢዎች]] ውስጥ ይክፈቱ። የባንክ ሂሳብዎ [[ቅንብሮች]] ውስጥ [[ደንበኞች የሚከፍሉበት]] ስር ነው።",
      },
    ],
    next: ["collect-credit", "payment-check"],
    words:
      "reminder message sms telegram link page statement polite thank i have paid account number copy ማስታወሻ መልዕክት ሊንክ ገጽ ኤስኤምኤስ ቴሌግራም ከፍያለሁ ሂሳብ ቁጥር ምስጋና",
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
          en: "They owe for several things? Open them in [[Customers]] and take the payment there. It goes to what is due first.",
          am: "የብዙ ዕቃ ዕዳ አለባቸው? [[ደንበኞች]] ውስጥ ከፍተው ክፍያውን እዚያ ይቀበሉ። ቀኑ ከቀረበው ይጀምራል።",
        },
        careful: {
          en: "A wrong payment? Tap [[Undo]] beside it and write why. It goes back on the debt.",
          am: "ክፍያው ስህተት ነው? ከጎኑ [[ይቀልብሱ]]ን ነክተው ምክንያቱን ይጻፉ። ዕዳው ላይ ይመለሳል።",
        },
      },
      {
        title: { en: "They are late, or need more time", am: "ሲዘገዩ ወይም ጊዜ ሲጠይቁ" },
        points: [
          {
            en: "Send them a ((remind|polite reminder)), with a link to what they owe.",
            am: "((remind|ትሁት መልዕክት)) ይላኩላቸው። በሊንኩ ዕዳቸውን ያያሉ።",
          },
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
    next: ["remind", "owe-suppliers"],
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
