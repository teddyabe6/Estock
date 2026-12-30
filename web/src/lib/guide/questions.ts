import type { Question } from "./types";

/** What people ask, and what goes wrong: the answer first, then where to read more. */
export const questions: Question[] = [
  {
    ask: { en: "I cannot find a button the guide names.", am: "መመሪያው የሚለው ቁልፍ አይታየኝም።" },
    answer: [
      {
        en: "Each worker sees only the buttons for their own work. Ask the owner or a manager.",
        am: "ሰራተኛ የሚያየው የስራውን ቁልፎች ብቻ ነው። ባለቤቱን ወይም ስራ አስኪያጁን ይጠይቁ።",
      },
      {
        en: "If you are the owner, your app may be an old one. Put in the new one.",
        am: "ባለቤት ከሆኑ መተግበሪያዎ ያረጀ ሊሆን ይችላል። አዲሱን ይጫኑ።",
      },
    ],
    topic: "workers",
  },
  {
    ask: {
      en: "Suqe says there is not enough stock, but I have it here.",
      am: "ሱቄ በቂ ክምችት የለም ይላል፤ ዕቃው ግን እዚህ አለ።",
    },
    answer: [
      {
        en: "It came in and nobody wrote it down. Count that shelf, then sell.",
        am: "ዕቃው ሲገባ አልተመዘገበም። መደርደሪያውን ይቁጠሩ፤ ከዚያ ይሽጡ።",
      },
      {
        en: "Bought today? Write the purchase instead, so the cost is kept too.",
        am: "ዛሬ የተገዛ ነው? ወጪውም እንዲመዘገብ ግዢውን ይመዝግቡ።",
      },
    ],
    topic: "count-stock",
  },
  {
    ask: { en: "I sold the wrong thing.", am: "የተሳሳተ ዕቃ ሸጥኩ።" },
    answer: [
      {
        en: "Open the sale and cancel it, then sell the right thing. A manager or the owner can do this.",
        am: "ሽያጩን ከፍተው ይሰርዙት፤ ከዚያ ትክክለኛውን ይሽጡ። ይህን ስራ አስኪያጅ ወይም ባለቤት ያደርጋል።",
      },
      {
        en: "Only one item was wrong? Take back that one.",
        am: "የተሳሳተው አንድ ዕቃ ብቻ ነው? እሱን ብቻ ይመልሱ።",
      },
    ],
    topic: "receipts",
  },
  {
    ask: { en: "I wrote a sale as cash, but they will pay later.", am: "ደንበኛው በኋላ ይከፍላል፤ እኔ ግን በጥሬ መዘገብኩት።" },
    answer: [
      {
        en: "Cancel that sale and sell it again on credit, with the customer's name.",
        am: "ያንን ሽያጭ ይሰርዙ። ከዚያ በደንበኛው ስም በዱቤ እንደገና ይሽጡት።",
      },
    ],
    topic: "sell-on-credit",
  },
  {
    ask: { en: "Does Suqe send messages to my customers?", am: "ሱቄ ለደንበኞቼ መልዕክት ይልካል?" },
    answer: [
      {
        en: "No. Suqe only writes the message. You read it and send it from your own phone.",
        am: "አይልክም። ሱቄ መልዕክቱን ይጽፋል ብቻ። እርስዎ አንብበው ከስልክዎ ይልኩታል።",
      },
      {
        en: "An SMS costs what your phone company takes. One message counts as 2 or 3 SMS. Telegram uses only the internet.",
        am: "ኤስኤምኤስ የሚያስከፍለው የስልክዎን የተለመደ ሂሳብ ነው። አንዱ መልዕክት እንደ 2 ወይም 3 ኤስኤምኤስ ይቆጠራል። ቴሌግራም ኢንተርኔት ብቻ ይጠቀማል።",
      },
    ],
    topic: "remind",
  },
  {
    ask: {
      en: "Can other people see what my customer owes?",
      am: "የደንበኛዬን ዕዳ ሌላ ሰው ማየት ይችላል?",
    },
    answer: [
      {
        en: "Only somebody who has the link. It cannot be guessed, and no search finds it.",
        am: "የሚያየው ሊንኩ ያለው ሰው ብቻ ነው። ገምቶ ወይም በኢንተርኔት ፈልጎ የሚያገኘው የለም።",
      },
      {
        en: "Close the link on the customer's page, and it opens nothing any more.",
        am: "በደንበኛው ገጽ ላይ ሊንኩን ከዘጉት፣ ከእንግዲህ ምንም አይከፍትም።",
      },
    ],
    topic: "remind",
  },
  {
    ask: { en: "I typed the wrong price for an item.", am: "የዕቃውን ዋጋ ተሳስቼ አስገባሁ።" },
    answer: [
      {
        en: "Change the price. It is right from the next sale.",
        am: "ዋጋውን ይቀይሩት። ከሚቀጥለው ሽያጭ ጀምሮ ይስተካከላል።",
      },
      {
        en: "Sales already made keep the old price. Cancel one and sell again if it matters.",
        am: "የተሸጡት በድሮው ዋጋ ይቆያሉ። አስፈላጊ ከሆነ ሰርዘው እንደገና ይሽጡ።",
      },
    ],
    topic: "prices",
  },
  {
    ask: { en: "How do I take a little off for one customer?", am: "ለአንድ ደንበኛ እንዴት ልቀንስ?" },
    answer: [
      {
        en: "Prepare a proforma, tap the item and write the lower price. Then turn it into a sale.",
        am: "ፕሮፎርማ ያዘጋጁ፤ ዕቃውን ነክተው ዝቅ ያለውን ዋጋ ይጻፉ። ከዚያ ወደ ሽያጭ ይቀይሩት።",
      },
    ],
    topic: "prices",
  },
  {
    ask: {
      en: "Goods cost me more every week. Which prices do I raise?",
      am: "ዕቃ በየሳምንቱ ይወደዳል። የትኛውን ዋጋ ልጨምር?",
    },
    answer: [
      {
        en: "Write down each purchase with what it cost. Suqe shows which price is too low now, and offers a better one.",
        am: "እያንዳንዱን ግዢ ከነዋጋው ይመዝግቡ። ሱቄ አሁን ትንሽ የሆነውን ዋጋ ያሳያል፤ የተሻለ ዋጋም ያቀርባል።",
      },
      {
        en: "Is a whole kind of goods dearer? Under [[Raise many at once]] you change them together.",
        am: "አንድ ዓይነት ዕቃ በሙሉ ተወዷል? [[ብዙ ዋጋ በአንድ ጊዜ ይጨምሩ]] ላይ በአንዴ ይቀይሯቸው።",
      },
    ],
    topic: "price-warning",
  },
  {
    ask: { en: "I wrote the wrong cost in a purchase.", am: "ግዢ ስመዘግብ የተሳሳተ ዋጋ ጻፍኩ።" },
    answer: [
      {
        en: "Open the item, tap [[Change its name, unit or kind]] and write the right number under [[It costs you]].",
        am: "ዕቃውን ከፍተው [[ስሙን፣ መለኪያውን ወይም ዓይነቱን ይቀይሩ]]ን ይንኩ። [[የእርስዎ ወጪ]] ላይ ትክክለኛውን ይጻፉ።",
      },
      {
        en: "The purchase itself stays as you wrote it, and so does what you owe the supplier.",
        am: "ግዢው ራሱ ግን እንደጻፉት ይቆያል። የአቅራቢው ዕዳም እንዲሁ ነው።",
      },
    ],
    topic: "price-warning",
  },
  {
    ask: {
      en: "The customer shows me a picture of the payment. Is that enough?",
      am: "ደንበኛው የክፍያውን ፎቶ አሳየኝ። ይበቃል?",
    },
    answer: [
      {
        en: "No. A picture can be made up, or be of an old payment.",
        am: "አይበቃም። ፎቶው የተቀነባበረ ወይም የቆየ ክፍያ ሊሆን ይችላል።",
      },
      {
        en: "Wait for the bank's message, or have Suqe check the payment number.",
        am: "የባንኩን መልዕክት ይጠብቁ፣ ወይም የክፍያ ቁጥሩን በሱቄ ያረጋግጡ።",
      },
    ],
    topic: "payment-check",
  },
  {
    ask: {
      en: "Why does the payment check need another app?",
      am: "የገባ ገንዘብ ማረጋገጫ ለምን ሌላ መተግበሪያ ይፈልጋል?",
    },
    answer: [
      {
        en: "It reads the bank's messages. The app your workers use can never read a message.",
        am: "የባንክ መልዕክት ስለሚያነብ ነው። ሰራተኞችዎ የሚጠቀሙበት መተግበሪያ መልዕክት ማንበብ አይችልም።",
      },
      {
        en: "Put it on one phone only: the owner's, where those messages come.",
        am: "በአንድ ስልክ ብቻ ይጫኑት፦ መልዕክቶቹ በሚመጡበት የባለቤቱ ስልክ።",
      },
    ],
    topic: "payment-check",
  },
  {
    ask: { en: "The SMS code did not come.", am: "የኤስኤምኤስ ኮዱ አልመጣም።" },
    answer: [
      {
        en: "Check the number, wait one minute and ask for it again.",
        am: "ቁጥሩን ያረጋግጡ፣ አንድ ደቂቃ ጠብቀው እንደገና ይጠይቁ።",
      },
      {
        en: "If you work in a shop, the owner can give you a code instead.",
        am: "በሱቅ የሚሰሩ ከሆነ ባለቤቱ ኮድ ሊሰጥዎት ይችላል።",
      },
    ],
    topic: "sign-in",
  },
  {
    ask: { en: "The profit looks too high.", am: "ትርፉ በጣም የበዛ ይመስላል።" },
    answer: [
      {
        en: "Some items have no cost, so all of their price looks like profit. Write what each one costs you.",
        am: "ወጪያቸው ያልተጻፈ ዕቃዎች አሉ፤ ስለዚህ ዋጋቸው በሙሉ ትርፍ ይመስላል። የእያንዳንዱን ወጪ ይጻፉ።",
      },
      {
        en: "Write down your expenses too: rent, wages and transport.",
        am: "ወጪዎችንም ይመዝግቡ፦ ኪራይ፣ ደመወዝና ትራንስፖርት።",
      },
    ],
    topic: "reports",
  },
  {
    ask: { en: "The drawer is short at night.", am: "ማታ ገንዘቡ ይጎድላል።" },
    answer: [
      {
        en: "Most often somebody paid for something and did not write it down.",
        am: "ብዙ ጊዜ አንድ ሰው ከፍሎ ሳይመዘግብ ቀርቶ ነው።",
      },
    ],
    topic: "end-of-day",
  },
  {
    ask: { en: "Goods go missing, and I do not know when.", am: "ዕቃ ይጎድላል፤ መቼ እንደሆነ ግን አላውቅም።" },
    answer: [
      {
        en: "Tap [[Count five items]] each evening. It takes two minutes, and says the same day what is missing.",
        am: "በየማታው [[5 ዕቃ ይቁጠሩ]]ን ይንኩ። 2 ደቂቃ ይወስዳል፤ የጎደለውን በዚያው ቀን ይነግርዎታል።",
      },
      {
        en: "Then [[What happened to it]] shows every sale, purchase and change of that item.",
        am: "ከዚያ [[ምን እንደደረሰበት]] የዕቃውን ሽያጭ፣ ግዢና ለውጥ ሁሉ ያሳያል።",
      },
    ],
    topic: "five-items",
  },
  {
    ask: { en: "The evening message did not come.", am: "የማታ መልዕክቱ አልመጣም።" },
    answer: [
      {
        en: "Open [[Evening message]] in the app. The day's answer is there, and when the next message comes.",
        am: "በመተግበሪያው [[የማታ መልዕክት]]ን ይክፈቱ። የቀኑ መልስና ቀጣዩ መልዕክት የሚመጣበት ሰዓት እዚያ አለ።",
      },
      {
        en: "On some days Telegram may not open in Ethiopia. The message waits there until it does.",
        am: "ቴሌግራም በኢትዮጵያ የማይከፈትበት ቀን ሊኖር ይችላል። እስኪከፈት መልዕክቱ እዚያ ይጠብቅዎታል።",
      },
    ],
    topic: "evening-message",
  },
  {
    ask: { en: "Can two of us use Suqe at once?", am: "ሁለት ሰው በአንድ ጊዜ መጠቀም ይችላል?" },
    answer: [
      {
        en: "Yes. Add the other person as a worker, so each sale says who made it.",
        am: "አዎ። ሌላውን ሰው እንደ ሰራተኛ ይጨምሩ። እያንዳንዱ ሽያጭ የማን እንደሆነ ይታወቃል።",
      },
      {
        en: "You can also sign in on your phone and on a computer at the same time.",
        am: "እርስዎም በስልክና በኮምፒውተር በአንድ ጊዜ መግባት ይችላሉ።",
      },
    ],
    topic: "workers",
  },
  {
    ask: { en: "I have a new phone.", am: "ስልክ ቀየርኩ።" },
    answer: [
      {
        en: "Open Suqe on the old one with internet first, so every sale is sent.",
        am: "መጀመሪያ በድሮው ስልክ ሱቄን በኢንተርኔት ይክፈቱ፤ ሁሉም ሽያጭ ይላካል።",
      },
      {
        en: "Then put Suqe on the new one and sign in. Everything is there.",
        am: "ከዚያ በአዲሱ ላይ ሱቄን ጭነው ይግቡ። ሁሉም እዚያ አለ።",
      },
    ],
    topic: "stay-safe",
  },
  {
    ask: { en: "It says I can only look, not sell.", am: "ለማየት ብቻ ይቻላል ይለኛል።" },
    answer: [
      {
        en: "The free months or the time you paid for have ended. Nothing is lost.",
        am: "ነጻው ጊዜ ወይም የከፈሉበት ጊዜ አልቋል። ምንም አልጠፋም።",
      },
      {
        en: "Pay for a plan and send the slip. Then you can sell again.",
        am: "ለጥቅል ከፍለው ደረሰኙን ይላኩ። ከዚያ እንደገና መሸጥ ይችላሉ።",
      },
    ],
    topic: "pay-for-suqe",
  },
  {
    ask: { en: "Is Suqe's receipt a tax receipt?", am: "የሱቄ ደረሰኝ የግብር ደረሰኝ ነው?" },
    answer: [
      {
        en: "No. It shows the customer what they bought. For tax, use the receipts the law asks of you.",
        am: "አይደለም። ደንበኛው የገዛውን ያሳያል። ለግብር ሕጉ የሚጠይቀውን ደረሰኝ ይጠቀሙ።",
      },
    ],
    topic: "receipts",
  },
  {
    ask: { en: "Can customers pay in my online shop?", am: "ደንበኞች በኦንላይን ሱቄ ላይ መክፈል ይችላሉ?" },
    answer: [
      {
        en: "Not on the page. They order, pay into your telebirr or bank, and send you the slip.",
        am: "በገጹ ላይ አይደለም። ያዝዛሉ፣ በቴሌብር ወይም በባንክ ይከፍላሉ፣ ደረሰኙን ይልካሉ።",
      },
    ],
    topic: "orders",
  },
  {
    ask: { en: "Can I take my records out of Suqe?", am: "መዝገቦቼን ከሱቄ ማውጣት እችላለሁ?" },
    answer: [
      {
        en: "Yes, on a computer. Sales, stock and credit each come out as a file for Excel.",
        am: "አዎ፣ በኮምፒውተር። ሽያጭ፣ ክምችትና ዱቤ ለኤክሴል በፋይል ይወጣሉ።",
      },
    ],
    topic: "reports",
  },
];
