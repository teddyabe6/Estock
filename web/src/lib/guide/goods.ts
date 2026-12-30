import type { Topic } from "./types";

/** Adding goods, buying them, counting them, and what they sell for. */
export const goods: Topic[] = [
  {
    slug: "add-goods",
    icon: "plus",
    title: { en: "Add your goods", am: "ዕቃ ማስገባት" },
    lead: {
      en: "Add an item once. Then you can sell it, count it and show it online.",
      am: "ዕቃውን አንዴ ያስገቡ። ከዚያ መሸጥ፣ መቁጠርና ኦንላይን ማሳየት ይችላሉ።",
    },
    who: "manager",
    parts: [
      {
        title: { en: "Add one item", am: "አንድ ዕቃ ማስገባት" },
        steps: [
          {
            en: "Tap [[Stock]] at the bottom, then [[Update stock]] at the top.",
            am: "ከታች [[ክምችት]]ን፣ ከዚያ ከላይ [[ክምችት ይመዝግቡ]]ን ይንኩ።",
            shot: "goods-update",
          },
          {
            en: "Choose [[Start selling something new]].",
            am: "[[አዲስ ዕቃ መሸጥ ይጀምሩ]] የሚለውን ይምረጡ።",
            shot: "goods-jobs",
          },
          {
            en: "Write the item's name.",
            am: "የዕቃውን ስም ይጻፉ።",
          },
          {
            en: "Choose what it is sold by: a piece, a kilo, a litre or something else.",
            am: "በምን እንደሚሸጥ ይምረጡ፦ በፍሬ፣ በኪሎ፣ በሊትር ወይም በሌላ።",
          },
          {
            en: "Write the price it [[Sells for]], and what [[It costs you]]. Suqe shows your profit on each.",
            am: "[[የመሸጫ ዋጋ]] እና [[የእርስዎ ወጪ]] ይጻፉ። ሱቄ ከእያንዳንዱ የሚያተርፉትን ያሳያል።",
          },
          {
            en: "Write how many you have now. Leave it empty to count them later.",
            am: "አሁን ስንት እንዳለዎት ይጻፉ። በኋላ ለመቁጠር ባዶ ይተዉት።",
            shot: "goods-form",
          },
          {
            en: "Tap [[Add it]].",
            am: "[[ይጨምሩት]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "The cost is optional, but without it Suqe cannot work out your profit.",
          am: "ወጪውን መጻፍ ግዴታ አይደለም። ያለ እሱ ግን ሱቄ ትርፍዎን ማስላት አይችልም።",
        },
      },
      {
        title: { en: "Easy to find, easy to sell", am: "በቀላሉ እንዲገኝ" },
        points: [
          {
            en: "Choose its kind, like drinks or clothes. The stock list can then show one kind at a time.",
            am: "ዓይነቱን ይምረጡ፣ ለምሳሌ መጠጥ ወይም ልብስ። ዝርዝሩም በዓይነት ይታያል።",
          },
          {
            en: "Add or rename kinds in [[More]], under [[Kinds of goods]].",
            am: "ዓይነቶችን ለመጨመር ወይም ለመቀየር [[ተጨማሪ]] ውስጥ [[የዕቃ ዓይነቶች]]ን ይክፈቱ።",
          },
          {
            en: "Write its name in the other language too. Search finds either one.",
            am: "ስሙን በሌላው ቋንቋም ይጻፉ። ፍለጋው በሁለቱም ያገኘዋል።",
          },
          {
            en: "Under [[More details]], say how few should be left before Suqe warns you.",
            am: "[[ተጨማሪ ዝርዝር]] ውስጥ፣ ስንት ሲቀር ሱቄ እንዲያስጠነቅቅዎ ይጻፉ።",
          },
          {
            en: "Its barcode goes there too, if you sell with a barcode scanner.",
            am: "በባርኮድ ማንበቢያ የሚሸጡ ከሆነ ባርኮዱንም እዚያው ይጻፉ።",
          },
        ],
      },
      {
        title: { en: "Add a photo", am: "ፎቶ ማስገባት" },
        steps: [
          {
            en: "Tap [[Stock]], then the item.",
            am: "[[ክምችት]]ን፣ ከዚያ ዕቃውን ይንኩ።",
          },
          {
            en: "Tap [[Take a photo]], or [[From your photos]] for one you already have.",
            am: "[[ፎቶ ያንሱ]]ን ይንኩ። ያለዎትን ፎቶ ለመጠቀም [[ከፎቶዎችዎ]]ን ይንኩ።",
            shot: "goods-photo",
          },
        ],
        tip: {
          en: "Buyers see the photo in your online shop.",
          am: "ገዢዎች ፎቶውን በኦንላይን ሱቅዎ ያዩታል።",
        },
      },
    ],
    computer: [
      {
        en: "Have a list in Excel? On a computer, open [[Products]] and tap [[Import spreadsheet]]. Suqe checks every row before it saves any.",
        am: "ዝርዝርዎ በኤክሴል አለ? በኮምፒውተር [[ዕቃዎች]]ን ከፍተው [[ከፋይል ያስገቡ]]ን ይንኩ። ሱቄ ከማስቀመጡ በፊት እያንዳንዱን ረድፍ ያጣራል።",
      },
      {
        en: "[[Download the template]] gives you an empty list with the right columns.",
        am: "[[ናሙናውን ያውርዱ]] ትክክለኛ ዓምዶች ያሉት ባዶ ዝርዝር ይሰጥዎታል።",
      },
    ],
    next: ["packs", "prices", "online-shop"],
    words: "product item goods create new photo picture barcode excel import ዕቃ መጨመር ምርት ፎቶ ባርኮድ ኤክሴል",
  },
  {
    slug: "packs",
    icon: "stock",
    title: { en: "Cartons, sacks and kilos", am: "ካርቶን፣ ጆንያና ኪሎ" },
    lead: {
      en: "Buy by the carton and sell by the piece. Suqe does the counting.",
      am: "በካርቶን ይግዙ፣ በፍሬ ይሽጡ። ሱቄ ይቆጥርልዎታል።",
    },
    who: "manager",
    parts: [
      {
        title: { en: "Add a pack to an item", am: "ለዕቃ ጥቅል መጨመር" },
        steps: [
          {
            en: "Tap [[Stock]], then the item, then the pencil at the top.",
            am: "[[ክምችት]]ን፣ ዕቃውን፣ ከዚያ ከላይ ያለውን እርሳስ ይንኩ።",
          },
          {
            en: "Under [[Packs]], tap [[Add a pack]].",
            am: "[[ጥቅሎች]] በሚለው ስር [[ጥቅል ይጨምሩ]]ን ይንኩ።",
          },
          {
            en: "Write its name, like “Carton”, and how many are in one.",
            am: "ስሙን፣ ለምሳሌ “ካርቶን”፣ እና በአንዱ ውስጥ ስንት እንዳለ ይጻፉ።",
          },
          {
            en: "Write the price of a whole one, if you sell it whole.",
            am: "ሙሉውን የሚሸጡ ከሆነ የአንዱን ዋጋ ይጻፉ።",
            shot: "packs-form",
          },
          {
            en: "Tap [[Save the changes]].",
            am: "[[ለውጦቹን ያስቀምጡ]]ን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "Sell a piece or a whole carton", am: "በፍሬ ወይም በካርቶን መሸጥ" },
        points: [
          {
            en: "At the till, tap the item for one piece, or the button under it for a whole pack.",
            am: "ሲሸጡ አንድ ፍሬ ለመጨመር ዕቃውን፣ ሙሉ ጥቅል ለመጨመር ከስሩ ያለውን ቁልፍ ይንኩ።",
            shot: "packs-till",
          },
          {
            en: "Selling a carton of 24 takes 24 pieces off the stock.",
            am: "የ24 ካርቶን ሲሸጡ ከክምችቱ 24 ፍሬ ይቀነሳል።",
          },
          {
            en: "When you buy, you can write cartons too.",
            am: "ሲገዙም በካርቶን መመዝገብ ይችላሉ።",
          },
        ],
      },
      {
        title: { en: "Sell by weight, or for an amount of money", am: "በክብደት ወይም በብር መሸጥ" },
        points: [
          {
            en: "For an item sold by the kilo, litre or metre, the till asks how much.",
            am: "በኪሎ፣ በሊትር ወይም በሜትር የሚሸጥ ዕቃ ሲነኩ ምን ያህል እንደሆነ ይጠየቃሉ።",
            shot: "packs-weight",
          },
          {
            en: "[[By amount]]: write the weight, like 1.5 kilos.",
            am: "[[በመጠን]]፦ ክብደቱን ይጻፉ፣ ለምሳሌ 1.5 ኪሎ።",
          },
          {
            en: "[[By money]]: write the birr, like 100, and Suqe works out the weight.",
            am: "[[በብር]]፦ ብሩን ይጻፉ፣ ለምሳሌ 100። ክብደቱን ሱቄ ያሰላል።",
          },
        ],
      },
    ],
    next: ["sell", "buy-stock"],
    words: "unit kg kilo litre metre weight carton box sack dozen መለኪያ ክብደት ሳጥን ደርዘን ኩንታል",
  },
  {
    slug: "prices",
    icon: "products",
    title: { en: "Change a price", am: "ዋጋ መቀየር" },
    lead: {
      en: "A new price is used from the next sale. Old sales keep theirs.",
      am: "አዲሱ ዋጋ ከሚቀጥለው ሽያጭ ይጀምራል። ያለፉ ሽያጮች አይቀየሩም።",
    },
    who: "manager",
    parts: [
      {
        steps: [
          {
            en: "Tap [[Stock]], then the item.",
            am: "[[ክምችት]]ን፣ ከዚያ ዕቃውን ይንኩ።",
          },
          {
            en: "Tap [[Change price]].",
            am: "[[ዋጋ ይቀይሩ]]ን ይንኩ።",
          },
          {
            en: "Write the new price and tap [[Save]].",
            am: "አዲሱን ዋጋ ጽፈው [[ያስቀምጡ]]ን ይንኩ።",
            shot: "price-change",
          },
        ],
      },
      {
        title: { en: "A lower price for one customer", am: "ለአንድ ደንበኛ ዋጋ መቀነስ" },
        points: [
          {
            en: "The till sells at the shop's price, whoever is selling.",
            am: "ማንም ቢሸጥ፣ የሽያጭ ገጹ በሱቁ ዋጋ ይሸጣል።",
          },
          {
            en: "To take less, prepare a ((proforma|proforma)), tap the item and write the lower price. Then turn it into a sale.",
            am: "ለመቀነስ ((proforma|ፕሮፎርማ)) ያዘጋጁ፤ ዕቃውን ነክተው ዝቅ ያለውን ዋጋ ይጻፉ። ከዚያ ወደ ሽያጭ ይቀይሩት።",
          },
          {
            en: "The owner can set the most a worker may take off, in [[Shop details]].",
            am: "ሰራተኛ ሊቀንስ የሚችለውን ከፍተኛ መጠን ባለቤቱ በ[[የሱቅ መረጃ]] ይወስናል።",
          },
        ],
      },
      {
        title: { en: "Let Suqe work out prices", am: "ዋጋውን ሱቄ እንዲያሰላ" },
        steps: [
          {
            en: "Open [[More]], then [[Price rule]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የዋጋ ደንብ]]ን ይክፈቱ።",
          },
          {
            en: "Write the percent to add to what an item costs you.",
            am: "በዕቃው የግዢ ዋጋ ላይ የሚጨመረውን መቶኛ ይጻፉ።",
            shot: "price-rule",
          },
          {
            en: "Tap [[Save]].",
            am: "[[ያስቀምጡ]]ን ይንኩ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "On a computer, Suqe then offers that price when you change an item or save a purchase.",
        am: "ከዚያ በኮምፒውተር ዕቃ ሲቀይሩ ወይም ግዢ ሲመዘግቡ ሱቄ ያንን ዋጋ ያቀርባል።",
      },
    ],
    next: ["price-warning", "proforma", "shop-details"],
    words: "price discount markup margin profit percent ቅናሽ ትርፍ መቶኛ",
  },
  {
    slug: "buy-stock",
    icon: "purchases",
    title: { en: "Buy stock", am: "ዕቃ ሲገዙ" },
    lead: {
      en: "Write down what you bought. The stock goes up by itself, and the purchase gets a number.",
      am: "የገዙትን ይመዝግቡ። ክምችቱ ራሱ ይጨምራል፤ ግዢውም ቁጥር ያገኛል።",
    },
    who: "manager",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Purchases]], and tap [[New purchase]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ግዢዎች]]ን ከፍተው [[አዲስ ግዢ]]ን ይንኩ።",
          },
          {
            en: "Under [[What arrived?]], write part of the item's name and tap it.",
            am: "[[ምን ገባ?]] በሚለው ላይ የዕቃውን ስም ከፊል ይጻፉና ዕቃውን ይንኩ።",
          },
          {
            en: "Write [[How many]] came and the [[Cost each]].",
            am: "[[ስንት]] እንደገባ እና [[የአንዱ ዋጋ]] ይጻፉ።",
          },
          {
            en: "Under [[Who it came from]], choose the supplier, or [[A new supplier…]].",
            am: "[[ከማን እንደመጣ]] ላይ አቅራቢውን ወይም [[አዲስ አቅራቢ…]] የሚለውን ይምረጡ።",
          },
          {
            en: "Paid for all of it? Leave [[Paid now]] empty. Paid a part? Write how much.",
            am: "ሙሉውን ከፈሉ? [[አሁን የተከፈለ]] ባዶ ይተዉ። ከፊሉን ከሆነ ምን ያህል እንደሆነ ይጻፉ።",
            shot: "buy-form",
          },
          {
            en: "Tap [[Add to the shelves]], check it, then tap [[Add it]].",
            am: "[[ወደ መደርደሪያ ይጨምሩ]]ን ይንኩ። አይተው [[ይጨመር]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "What you did not pay is kept as ((owe-suppliers|what you owe the supplier)). Did it cost more than last time? Suqe shows ((price-warning|which price to raise)).",
          am: "ያልከፈሉት ((owe-suppliers|ለአቅራቢው ያለብዎት ዕዳ)) ሆኖ ይቀመጣል። ከባለፈው ተወዷል? ሱቄ ((price-warning|የትኛውን ዋጋ እንደሚጨምሩ)) ያሳያል።",
        },
      },
      {
        title: { en: "Find a purchase again", am: "ያለፈ ግዢ መፈለግ" },
        points: [
          {
            en: "[[Purchases]] lists them all. Search by the number, the supplier or their invoice.",
            am: "[[ግዢዎች]] ሁሉንም ይዘረዝራል። በቁጥሩ፣ በአቅራቢው ወይም በደረሰኙ ይፈልጉ።",
            shot: "buy-list",
          },
          {
            en: "Tap one to see what you bought, for how much, and what is still owed.",
            am: "ምን በስንት እንደገዙና ያልተከፈለውን ለማየት ግዢውን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "Not on the list yet?", am: "ዕቃው ገና አልገባም?" },
        points: [
          {
            en: "Write its name under [[What arrived?]] and tap the line that adds it as a new product.",
            am: "ስሙን [[ምን ገባ?]] ላይ ይጻፉና እንደ አዲስ ዕቃ የሚጨምረውን መስመር ይንኩ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "On a computer you can also write the [[Transport cost]], [[Other costs]] and the [[Supplier invoice]] number.",
        am: "በኮምፒውተር [[የትራንስፖርት ወጪ]]፣ [[ሌሎች ወጪዎች]] እና [[የአቅራቢው ደረሰኝ]] ቁጥርንም መጻፍ ይችላሉ።",
      },
    ],
    next: ["price-warning", "owe-suppliers", "expenses"],
    words: "purchase receive delivery supplier restock refill invoice መግዛት ግዢ ገቢ ዕቃ አቅራቢ",
  },
  {
    slug: "price-warning",
    icon: "price",
    title: { en: "When goods cost you more", am: "ዕቃ ሲወደድብዎ" },
    lead: {
      en: "Bought at a higher price? The app shows what you now sell too cheaply. One tap changes the price.",
      am: "ዕቃ በውድ ገዙ? መተግበሪያው አሁን በርካሽ የሚሸጡትን ያሳያል። በአንድ ንክኪ ዋጋውን ይቀይራሉ።",
    },
    who: "manager",
    parts: [
      {
        title: { en: "After a purchase", am: "ከግዢ በኋላ" },
        steps: [
          {
            en: "Write down ((buy-stock|what you bought)), with the [[Cost each]].",
            am: "((buy-stock|የገዙትን)) ከ[[የአንዱ ዋጋ]] ጋር ይመዝግቡ።",
          },
          {
            en: "Is your own price too low now? It shows at once: what you sell it for, and what it cost you.",
            am: "የሚሸጡበት ዋጋ አሁን ትንሽ ከሆነ ወዲያው ይታያል፦ የሚሸጡበትና የገዙበት።",
            shot: "price-warning",
          },
          {
            en: "Tap the button with the new price on it. From now on it sells for that.",
            am: "አዲሱ ዋጋ ያለበትን ቁልፍ ይንኩ። ከዚያ ጀምሮ በአዲሱ ዋጋ ይሸጣል።",
          },
          {
            en: "Do you want a different price? Tap [[Another price]] and write it.",
            am: "ሌላ ዋጋ ይፈልጋሉ? [[ሌላ ዋጋ]]ን ነክተው ይጻፉ።",
          },
          {
            en: "Is it meant to be cheap? Tap [[Leave it]]. You hear of it again when it costs you more.",
            am: "ሆን ብለው በርካሽ ይሸጡታል? [[እንዳለ ይቆይ]]ን ይንኩ። እንደገና ሲወደድ ይነገርዎታል።",
          },
        ],
        tip: {
          en: "No price ever changes by itself. If you tapped the wrong button, tap [[Put the old price back]].",
          am: "ምንም ዋጋ በራሱ አይቀየርም። በስህተት ከቀየሩ [[ወደ ቀድሞው ዋጋ ይመልሱ]]ን ይንኩ።",
        },
      },
      {
        title: { en: "What the app looks at", am: "መተግበሪያው የሚያየው" },
        points: [
          {
            en: "It holds your price against what you last paid for one, with its share of the transport.",
            am: "የሚሸጡበትን ዋጋ በመጨረሻ ከገዙበት ጋር ያወዳድራል። የትራንስፖርቱ ድርሻም ይቆጠራል።",
          },
          {
            en: "It speaks up when you make nothing on it, or when a quarter of what you made is gone.",
            am: "የሚነግርዎት ምንም የማያተርፉበት ሲሆን፣ ወይም ከትርፍዎ ሩቡ ሲጠፋ ነው።",
          },
          {
            en: "The price it offers lets you earn the same share as before.",
            am: "የሚያቀርበው ዋጋ እንደ ቀድሞው እንዲያተርፉ የሚያደርግ ነው።",
          },
          {
            en: "Is the cost suddenly twice as high? It may be a slip. Tap [[Correct the cost]] and write the right one. The purchase itself stays as you wrote it.",
            am: "የግዢ ዋጋው በድንገት እጥፍ ሆኗል? የአጻጻፍ ስህተት ሊሆን ይችላል። [[የግዢ ዋጋውን ያስተካክሉ]]ን ነክተው ትክክለኛውን ይጻፉ። ግዢው ራሱ ግን እንደጻፉት ይቆያል።",
          },
          {
            en: "A worker's phone has the new price the next time the app is opened there.",
            am: "የሰራተኛው ስልክ አዲሱን ዋጋ የሚያገኘው መተግበሪያው እዚያ እንደገና ሲከፈት ነው።",
          },
        ],
      },
      {
        title: { en: "No time just now?", am: "አሁን ጊዜ የለዎትም?" },
        points: [
          {
            en: "Tap [[Later]]. While a price waits for you, [[Home]] says so.",
            am: "[[በኋላ]]ን ይንኩ። የሚጠብቅዎት ዋጋ እስካለ ድረስ [[መነሻ]] ላይ ይታያል።",
          },
          {
            en: "You find them all under [[More]], then [[Prices to look at]].",
            am: "ሁሉንም [[ተጨማሪ]]ን፣ ከዚያ [[ዋጋ ይመልከቱ]]ን ሲከፍቱ ያገኛሉ።",
          },
          {
            en: "[[Change them all]] shows each price as it is and as it will be. Then one tap changes them.",
            am: "[[ሁሉንም ይቀይሩ]] የእያንዳንዱን የአሁኑንና አዲሱን ዋጋ ያሳያል። ከዚያ በአንድ ንክኪ ይቀየራሉ።",
          },
        ],
      },
      {
        title: { en: "Raise a whole kind at once", am: "የአንድ ዓይነት ዕቃ ዋጋ በአንዴ መጨመር" },
        steps: [
          {
            en: "Open [[Prices to look at]]. Under [[Raise many at once]] choose a kind of goods, or [[All goods]].",
            am: "[[ዋጋ ይመልከቱ]]ን ይክፈቱ። [[ብዙ ዋጋ በአንድ ጊዜ ይጨምሩ]] ስር የዕቃውን ዓይነት ወይም [[ሁሉም ዕቃ]]ን ይምረጡ።",
          },
          {
            en: "It says how many of them cost you more now. Under [[How much higher?]] choose the percent.",
            am: "ከእነዚህ ስንቱ እንደተወደደ ይናገራል። [[በምን ያህል ይጨመር?]] ላይ መቶኛውን ይምረጡ።",
          },
          {
            en: "Look at each price as it is and as it will be. Take the tick off what should stay as it is.",
            am: "የእያንዳንዱን የአሁኑንና አዲሱን ዋጋ ይዩ። እንዳለ የሚቆየውን ምልክቱን ያጥፉ።",
            shot: "price-raise",
          },
          {
            en: "Tap the button at the bottom. It says how many prices go up.",
            am: "ከታች ያለውን ቁልፍ ይንኩ። የስንት ዕቃ ዋጋ እንደሚጨምር ይናገራል።",
          },
        ],
        tip: {
          en: "Did you change your mind? [[Raised lately]] can put the old prices back, for a week.",
          am: "ሐሳብዎን ቀየሩ? [[በቅርቡ የተጨመሩ]] ላይ እስከ አንድ ሳምንት ድረስ ወደ ቀድሞው ዋጋ መመለስ ይችላሉ።",
        },
      },
      {
        title: { en: "Asked why your price went up?", am: "ዋጋው ለምን እንደጨመረ ቢጠየቁ" },
        points: [
          {
            en: "Every card names the purchase it comes from. Tap its number: it shows what you paid, when, and to whom.",
            am: "እያንዳንዱ ካርድ ከየትኛው ግዢ እንደመጣ ይናገራል። ቁጥሩን ሲነኩ ስንት፣ መቼና ለማን እንደከፈሉ ያሳያል።",
          },
          {
            en: "Keep the supplier's receipt as well.",
            am: "የአቅራቢውንም ደረሰኝ ያስቀምጡ።",
          },
        ],
        careful: {
          en: "The government sets the price of some goods. Leave those out when you raise prices.",
          am: "የአንዳንድ ዕቃዎችን ዋጋ የሚወስነው መንግሥት ነው። ዋጋ ሲጨምሩ እነሱን ይተዉ።",
        },
      },
    ],
    computer: [
      {
        en: "On a computer, [[Prices to look at]] is on the [[Products]] page.",
        am: "በኮምፒውተር [[ዋጋ ይመልከቱ]] [[ዕቃዎች]] ገጽ ላይ ነው።",
      },
    ],
    next: ["prices", "buy-stock", "evening-message"],
    words:
      "expensive dear dearer inflation dollar birr supplier raised increase raise cheap loss profit margin percent ተወደደ ውድ ጨመረ ጭማሪ ርካሽ ኪሳራ ትርፍ መቶኛ ዶላር",
  },
  {
    slug: "see-stock",
    icon: "stock",
    title: { en: "See what is left", am: "ስንት እንደቀረ ማየት" },
    lead: {
      en: "Know what is running out before a customer asks for it.",
      am: "ደንበኛ ከመጠየቁ በፊት እያለቀ ያለውን ይወቁ።",
    },
    who: "everyone",
    parts: [
      {
        title: { en: "The stock list", am: "የክምችት ዝርዝር" },
        points: [
          {
            en: "[[Stock]] lists every item with how many are left.",
            am: "[[ክምችት]] እያንዳንዱን ዕቃ ከቀረው ብዛት ጋር ይዘረዝራል።",
          },
          {
            en: "Tap [[Needs restocking]] to see only what to buy.",
            am: "የሚገዛውን ብቻ ለማየት [[መሞላት ያለባቸው]]ን ይንኩ።",
            shot: "stock-list",
          },
          {
            en: "A branch name beside it shows that branch alone.",
            am: "ከጎኑ ያለው የቅርንጫፍ ስም ያንን ቅርንጫፍ ብቻ ያሳያል።",
          },
          {
            en: "Suqe also warns you in [[More]], under [[Notifications]].",
            am: "ሱቄ በ[[ተጨማሪ]] ውስጥ [[ማሳወቂያዎች]] ላይም ያስጠነቅቅዎታል።",
          },
        ],
      },
      {
        title: { en: "What happened to an item", am: "ዕቃው ምን እንደደረሰበት" },
        points: [
          {
            en: "Tap an item to see how many each branch has.",
            am: "በየቅርንጫፉ ስንት እንዳለ ለማየት ዕቃውን ይንኩ።",
          },
          {
            en: "[[What happened to it]] lists every sale, purchase and count, with who did it.",
            am: "[[ምን እንደደረሰበት]] እያንዳንዱን ሽያጭ፣ ግዢና ቆጠራ ከሠራው ሰው ጋር ይዘረዝራል።",
            shot: "stock-history",
          },
        ],
      },
    ],
    next: ["buy-stock", "count-stock", "branches"],
    words: "inventory low stock alert warning quantity history ክምችት ማነስ ማስጠንቀቂያ ታሪክ",
  },
  {
    slug: "count-stock",
    icon: "count",
    title: { en: "Count the shelf, and broken goods", am: "ክምችት መቁጠርና የተበላሸ ዕቃ" },
    lead: {
      en: "When the app and the shelf do not agree, tell Suqe what is really there.",
      am: "መተግበሪያውና መደርደሪያው ካልተስማሙ፣ በትክክል ያለውን ለሱቄ ይንገሩ።",
    },
    who: "stock",
    parts: [
      {
        title: { en: "Count a shelf", am: "መደርደሪያ መቁጠር" },
        steps: [
          {
            en: "Tap [[Stock]], [[Update stock]], then [[Count a shelf]].",
            am: "[[ክምችት]]ን፣ [[ክምችት ይመዝግቡ]]ን፣ ከዚያ [[መደርደሪያ ይቁጠሩ]]ን ይንኩ።",
          },
          {
            en: "Beside each item, write what you really count. Leave the others empty.",
            am: "ከእያንዳንዱ ዕቃ ጎን በትክክል የቆጠሩትን ይጻፉ። ሌሎቹን ባዶ ይተዉ።",
            shot: "count-shelf",
          },
          {
            en: "Tap the button at the bottom and look at what will change.",
            am: "ከታች ያለውን ቁልፍ ነክተው የሚቀየረውን ይመልከቱ።",
          },
          {
            en: "Tap [[Save the count]].",
            am: "[[ቆጠራውን ያስቀምጡ]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "Count a few shelves each week. It is easier than the whole shop once a year. Or let the app pick ((five-items|five items a day)).",
          am: "በየሳምንቱ ጥቂት መደርደሪያ ይቁጠሩ። በዓመት አንዴ ሁሉንም ከመቁጠር ይቀላል። ወይም መተግበሪያው ((five-items|በቀን 5 ዕቃ)) ይምረጥልዎት።",
        },
      },
      {
        title: { en: "Something broke or went missing", am: "የተሰበረ ወይም የጠፋ ዕቃ" },
        steps: [
          {
            en: "Tap [[Stock]], [[Update stock]], then [[Something broke or went missing]].",
            am: "[[ክምችት]]ን፣ [[ክምችት ይመዝግቡ]]ን፣ ከዚያ [[የተሰበረ ወይም የጠፋ ዕቃ]]ን ይንኩ።",
          },
          {
            en: "Say what happened: [[Broke or went off]], [[Lost or stolen]] or [[Found more]].",
            am: "የሆነውን ይምረጡ፦ [[ተሰብሯል ወይም ተበላሽቷል]]፣ [[ጠፍቷል ወይም ተሰርቋል]] ወይም [[ተጨማሪ ተገኘ]]።",
          },
          {
            en: "Find the item and write how many.",
            am: "ዕቃውን ፈልገው ብዛቱን ይጻፉ።",
            shot: "count-broken",
          },
          {
            en: "Tap the button at the bottom. They leave the stock as a loss.",
            am: "ከታች ያለውን ቁልፍ ይንኩ። ዕቃዎቹ እንደ ኪሳራ ከክምችት ይቀነሳሉ።",
          },
        ],
      },
    ],
    next: ["five-items", "see-stock", "branches"],
    words: "stocktake inventory count adjust damage loss expired stolen ቆጠራ ኪሳራ የተበላሸ የጠፋ ጊዜው ያለፈ",
  },
  {
    slug: "five-items",
    icon: "five",
    title: { en: "Count five items each evening", am: "በየማታው 5 ዕቃ መቁጠር" },
    lead: {
      en: "The app picks five items, you count them on the shelf, and it says if any are missing. It takes two minutes.",
      am: "መተግበሪያው 5 ዕቃ ይመርጣል፤ እርስዎ መደርደሪያ ላይ ይቆጥሯቸዋል። የጎደለ ካለ ይነግርዎታል። 2 ደቂቃ ይበቃል።",
    },
    who: "everyone",
    parts: [
      {
        title: { en: "Count them", am: "መቁጠር" },
        steps: [
          {
            en: "Open [[More]], then [[Count five items]]. After the first time it waits on [[Home]] every evening.",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[5 ዕቃ ይቁጠሩ]]ን ይክፈቱ። አንዴ ከቆጠሩ በኋላ በየማታው በ[[መነሻ]] ይጠብቅዎታል።",
          },
          {
            en: "Tap [[Begin]]. The app picks five items of your shop.",
            am: "[[ይጀምሩ]]ን ይንኩ። መተግበሪያው ከሱቅዎ 5 ዕቃ ይመርጣል።",
          },
          {
            en: "Go to the first one and count it. Write the number and tap [[Save]]. The next one opens.",
            am: "ወደ መጀመሪያው ዕቃ ሄደው ይቁጠሩ። ቁጥሩን ጽፈው [[ያስቀምጡ]]ን ይንኩ። ቀጣዩ ዕቃ ይከፈታል።",
            shot: "five-count",
          },
          {
            en: "The number does not fit? Suqe asks you to look again, and to count once more.",
            am: "ቁጥሩ ካልገጠመ ሱቄ እንደገና አይተው እንዲቆጥሩ ይጠይቅዎታል።",
          },
          {
            en: "After the second count it says how many are missing, and what they are worth.",
            am: "ከሁለተኛው ቆጠራ በኋላ ስንት እንደጎደለና ዋጋውን ይናገራል።",
            shot: "five-missing",
          },
        ],
        tip: {
          en: "Do the goods come in cartons? Write the full cartons and the [[Loose ones]] each in their own place.",
          am: "ዕቃው በካርቶን የሚመጣ ከሆነ ሙሉ ካርቶኑንና [[ነጠላ]]ውን ለየብቻ ይጻፉ።",
        },
      },
      {
        title: { en: "Something is missing?", am: "ዕቃ ጎድሏል?" },
        points: [
          {
            en: "It may be a sale nobody wrote down. Write it down, then tap [[Count again]].",
            am: "ያልተመዘገበ ሽያጭ ሊሆን ይችላል። ሽያጩን ይመዝግቡ፤ ከዚያ [[እንደገና ይቁጠሩ]]ን ይንኩ።",
          },
          {
            en: "One item is short, and another like it is one too many? Then the sale was written for the wrong one.",
            am: "አንዱ ጎድሎ ተመሳሳዩ በልጧል? ሽያጩ በስህተት በሌላው ዕቃ ተመዝግቧል ማለት ነው።",
          },
          {
            en: "There are more than there should be? Goods may have come in that nobody wrote down. ((buy-stock|Write them down)).",
            am: "ከሚጠበቀው ይበልጣል? የገባ ዕቃ ሳይመዘገብ ቀርቶ ይሆናል። ((buy-stock|ግዢውን ይመዝግቡ))።",
          },
          {
            en: "[[What happened to it]] lists every sale and purchase of that item, with who did it.",
            am: "[[ምን እንደደረሰበት]] የዚያን ዕቃ ሽያጭና ግዢ ከሠራው ሰው ጋር ይዘረዝራል።",
          },
          {
            en: "Did two break this morning? Tap [[Do you know why?]] and write it. The owner reads it.",
            am: "ጠዋት ሁለት ተሰብረው ነበር? [[ምክንያቱን ያውቃሉ?]]ን ነክተው ይጻፉ። ባለቤቱ ያነበዋል።",
          },
          {
            en: "They are really gone? The owner, a manager or the stock keeper taps [[Put the stock right]].",
            am: "በእርግጥ የሉም? ባለቤቱ፣ ስራ አስኪያጁ ወይም ዕቃ ጠባቂው [[ክምችቱን ያስተካክሉ]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "Ask before you blame anybody. A mistake in writing looks the same as something taken.",
          am: "ማንንም ከመውቀስዎ በፊት ይጠይቁ። የመመዝገብ ስህተትና የተወሰደ ዕቃ በቁጥር ሲታዩ አንድ ናቸው።",
        },
      },
      {
        title: { en: "What the owner sees", am: "ባለቤቱ የሚያየው" },
        points: [
          {
            en: "The ((evening-message|evening message)) says that all five are right, or what is missing and its worth.",
            am: "((evening-message|የማታ መልዕክቱ)) 5ቱም ልክ መሆናቸውን፣ ወይም የጎደለውን ከነዋጋው ይናገራል።",
          },
          {
            en: "Choose another day on the same page. It shows that day's count, and who made it.",
            am: "በዚሁ ገጽ ላይ ሌላ ቀን ይምረጡ። የዚያን ቀን ቆጠራና ማን እንደቆጠረ ያሳያል።",
          },
          {
            en: "Was a number changed after Suqe had said how many there should be? The owner sees that too.",
            am: "ሱቄ ስንት መኖር እንዳለበት ከተናገረ በኋላ ቁጥሩ ከተቀየረ ባለቤቱ ያየዋል።",
          },
          {
            en: "A shop that counts on most days, and today did not? The message says that as well.",
            am: "ብዙ ቀን የሚቆጥር ሱቅ ዛሬ ካልቆጠረ መልዕክቱ ይናገራል።",
          },
        ],
      },
      {
        title: { en: "How the five are picked", am: "5ቱ እንዴት ይመረጣሉ" },
        points: [
          {
            en: "Nobody knows beforehand which ones come. Once picked, they stay the same all day.",
            am: "የትኞቹ እንደሚመረጡ ማንም አስቀድሞ አያውቅም። ከተመረጡ በኋላ ቀኑን ሙሉ አይቀየሩም።",
          },
          {
            en: "An item that did not fit last time comes again. Goods that sell a lot or cost more come more often.",
            am: "ባለፈው ያልገጠመ ዕቃ እንደገና ይመጣል። ብዙ የሚሸጥ ወይም ውድ ዕቃ ቶሎ ቶሎ ይመረጣል።",
          },
          {
            en: "Goods sold by weight are not picked, nor goods with more than 100 to count. ((count-stock|Count those yourself)).",
            am: "በሚዛን የሚሸጥና ከ100 በላይ የሚቆጠር ዕቃ አይመረጥም። ((count-stock|እሱን ራስዎ ይቁጠሩ))።",
          },
          {
            en: "Each branch has its own five, once a day.",
            am: "እያንዳንዱ ቅርንጫፍ በቀን አንድ ጊዜ የራሱ 5 ዕቃ አለው።",
          },
        ],
        careful: {
          en: "How many there should be is not shown before the count. But whoever may open [[Stock]] can look it up there. So now and then, count the five yourself.",
          am: "የሚጠበቀው ቁጥር ከመቁጠር በፊት አይታይም። [[ክምችት]]ን የሚከፍት ሰው ግን እዚያ ሊያየው ይችላል። አንዳንዴ ራስዎ ይቁጠሩ።",
        },
      },
    ],
    computer: [
      {
        en: "[[Count five items]] is in the menu. Write a number and press Enter: the next item opens, ready for its number.",
        am: "[[5 ዕቃ ይቁጠሩ]] በዝርዝሩ ውስጥ ነው። ቁጥሩን ጽፈው Enter ይጫኑ፤ ቀጣዩ ዕቃ ይከፈታል።",
      },
    ],
    next: ["evening-message", "count-stock", "end-of-day"],
    words:
      "five count evening missing lost stolen theft shelf check random trust worker honest አምስት ቆጠራ ማታ የጎደለ የጠፋ ስርቆት መደርደሪያ እምነት ሰራተኛ",
  },
];
