import type { Topic } from "./types";

/** The online shop, the orders it brings, and proformas. */
export const online: Topic[] = [
  {
    slug: "online-shop",
    icon: "shop",
    title: { en: "Your online shop", am: "የኦንላይን ሱቅዎ" },
    lead: {
      en: "Your goods already have a page of their own. Share its link and customers can order.",
      am: "ዕቃዎችዎ የራሳቸው ገጽ አላቸው። ሊንኩን ሲያጋሩ ደንበኞች ማዘዝ ይችላሉ።",
    },
    who: "manager",
    parts: [
      {
        title: { en: "Share your shop", am: "ሱቅዎን ማጋራት" },
        steps: [
          {
            en: "Tap [[Shop]] at the bottom, then [[Copy the link]].",
            am: "ከታች [[ሱቅ]]ን፣ ከዚያ [[ሊንኩን ይቅዱ]]ን ይንኩ።",
            shot: "shop",
          },
          {
            en: "Paste it on Telegram, Facebook or TikTok, or send it to a customer.",
            am: "በቴሌግራም፣ በፌስቡክ ወይም በቲክቶክ ይለጥፉት። ለደንበኛም መላክ ይችላሉ።",
          },
          {
            en: "Tap [[See it as a customer]] to look at it yourself.",
            am: "እርስዎም ለማየት [[እንደ ደንበኛ ይመልከቱት]]ን ይንኩ።",
          },
        ],
      },
      {
        title: { en: "Make it easy to buy from you", am: "በቀላሉ እንዲገዙዎት" },
        points: [
          {
            en: "Under [[How buyers contact you]], check your phone number and add your Telegram name.",
            am: "[[ገዢዎች እርስዎን የሚያገኙበት]] ላይ ስልክዎን ያረጋግጡ፣ የቴሌግራም ስምዎንም ይጨምሩ።",
          },
          {
            en: "((add-goods|Add a photo)) to each item. Goods with a photo sell better.",
            am: "ለእያንዳንዱ ዕቃ ((add-goods|ፎቶ ይጨምሩ))። ፎቶ ያለው ዕቃ የበለጠ ይሸጣል።",
          },
          {
            en: "To hide one item, open it, tap the pencil and turn off [[Show it in your online shop]].",
            am: "አንድን ዕቃ ለመደበቅ ከፍተው እርሳሱን ይንኩ። [[በኦንላይን ሱቅዎ ላይ ያሳዩት]]ን ያጥፉ።",
          },
          {
            en: "To close the whole shop for a while, turn off [[Open to customers]].",
            am: "ሱቁን በሙሉ ለጊዜው ለመዝጋት [[ለደንበኞች ክፍት]]ን ያጥፉ።",
          },
        ],
      },
      {
        title: { en: "How it works", am: "እንዴት እንደሚሰራ" },
        points: [
          {
            en: "Customers see the same stock as your counter. You never keep two lists.",
            am: "ደንበኞች የሚያዩት የሱቅዎን ክምችት ነው። ሁለት ዝርዝር መያዝ አያስፈልግም።",
          },
          {
            en: "They choose goods and send you an ((orders|order)). They do not pay on the page.",
            am: "ዕቃ መርጠው ((orders|ትዕዛዝ)) ይልኩልዎታል። በገጹ ላይ ግን አይከፍሉም።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "Your goods also show in the Suqe market, beside other shops. On a computer, turn that off with [[List on the central marketplace]].",
        am: "ዕቃዎችዎ በሱቄ ገበያ ከሌሎች ሱቆች ጋርም ይታያሉ። በኮምፒውተር [[በዋናው ገበያ ላይ ያሳዩ]]ን አጥፍተው ማስቀረት ይችላሉ።",
      },
    ],
    next: ["orders", "add-goods", "shop-details"],
    words: "ecommerce website link telegram facebook tiktok store ድረ ገጽ ሊንክ ቴሌግራም ኦንላይን",
  },
  {
    slug: "orders",
    icon: "basket",
    title: { en: "Orders from customers", am: "የደንበኛ ትዕዛዝ" },
    lead: {
      en: "Confirm the prices, check the money came, then hand over the goods.",
      am: "ዋጋውን ያረጋግጡ፣ ገንዘቡ መግባቱን ይመልከቱ፣ ከዚያ ዕቃውን ያስረክቡ።",
    },
    who: "manager",
    parts: [
      {
        title: { en: "Answer a new order", am: "አዲስ ትዕዛዝ መመለስ" },
        steps: [
          {
            en: "A red number on [[Shop]] means an order is waiting. Tap [[Shop]], then the order.",
            am: "[[ሱቅ]] ላይ ያለ ቀይ ቁጥር የሚጠብቅ ትዕዛዝ እንዳለ ያሳያል። [[ሱቅ]]ን፣ ከዚያ ትዕዛዙን ይንኩ።",
          },
          {
            en: "Check the prices. Tap a line to change its price or how many.",
            am: "ዋጋዎቹን ይመልከቱ። ዋጋ ወይም ብዛት ለመቀየር መስመሩን ይንኩ።",
          },
          {
            en: "Tap [[Confirm the prices and send]]. The customer sees them on their link.",
            am: "[[ዋጋዎቹን አረጋግጠው ይላኩ]]ን ይንኩ። ደንበኛው በሊንኩ ላይ ያየዋል።",
            shot: "order",
          },
        ],
        tip: {
          en: "Cannot supply it? Tap [[Turn it down]] and say why. A quick no is better than silence.",
          am: "ማቅረብ አይችሉም? [[ውድቅ ይሁን]]ን ነክተው ምክንያቱን ይጻፉ። ፈጣን መልስ ከዝምታ ይሻላል።",
        },
      },
      {
        title: { en: "They say they have paid", am: "ከፍያለሁ ሲሉ" },
        steps: [
          {
            en: "Open the order and tap [[See the slip]].",
            am: "ትዕዛዙን ከፍተው [[ደረሰኙን ይመልከቱ]]ን ይንኩ።",
          },
          {
            en: "Open your own telebirr or bank app. Look for the same amount.",
            am: "የራስዎን ቴሌብር ወይም የባንክ መተግበሪያ ይክፈቱ። ያንን መጠን ይፈልጉ።",
          },
          {
            en: "It is there? Tap [[It arrived]]. It is not? Tap [[Not found]].",
            am: "ገብቷል? [[ደርሷል]]ን ይንኩ። ካልገባ [[አልተገኘም]]ን ይንኩ።",
            shot: "order-paid",
          },
        ],
        careful: {
          en: "A slip can be faked. Trust your account, never the picture.",
          am: "ደረሰኝ ሊጭበረበር ይችላል። የሚያምኑት ሂሳብዎን እንጂ ምስሉን አይደለም።",
        },
      },
      {
        title: { en: "Hand over the goods", am: "ዕቃውን ማስረከብ" },
        points: [
          {
            en: "Tap [[Turn it into a sale]]. The goods leave the stock, and it joins your sales.",
            am: "[[ወደ ሽያጭ ይቀይሩት]]ን ይንኩ። ዕቃው ከክምችት ይወጣል፤ ከሽያጮችዎም ጋር ይመዘገባል።",
          },
          {
            en: "Not paid in full? What is left goes on the customer's credit.",
            am: "ሙሉውን አልከፈሉም? ቀሪው በደንበኛው ዱቤ ላይ ይመዘገባል።",
          },
        ],
      },
      {
        title: { en: "A question, not an order", am: "ትዕዛዝ ሳይሆን ጥያቄ ከሆነ" },
        points: [
          {
            en: "Call them back with the price. Then tap [[I have answered it]].",
            am: "ዋጋውን ይዘው ይደውሉላቸው። ከዚያ [[መልሼዋለሁ]]ን ይንኩ።",
          },
        ],
      },
    ],
    next: ["online-shop", "proforma"],
    words: "order request slip payment proof telebirr delivery question ትዕዛዝ ማዘዝ ማስረከብ ደረሰኝ",
  },
  {
    slug: "proforma",
    icon: "sales",
    title: { en: "Prepare a proforma", am: "ፕሮፎርማ ማዘጋጀት" },
    lead: {
      en: "A price offer with your name on it, sent in a minute. It is not a sale yet.",
      am: "ስምዎ ያለበት የዋጋ ዝርዝር በአንድ ደቂቃ ይላካል። ገና ሽያጭ አይደለም።",
    },
    who: "manager",
    parts: [
      {
        steps: [
          {
            en: "Tap [[Shop]], then [[New proforma]].",
            am: "[[ሱቅ]]ን፣ ከዚያ [[አዲስ ፕሮፎርማ]]ን ይንኩ።",
          },
          {
            en: "Tap [[Choose the customer]].",
            am: "[[ደንበኛውን ይምረጡ]]ን ይንኩ።",
          },
          {
            en: "Find each item and tap it. Tap a line to write how many.",
            am: "እያንዳንዱን ዕቃ ፈልገው ይንኩ። ብዛቱን ለመጻፍ መስመሩን ይንኩ።",
            shot: "proforma-form",
          },
          {
            en: "Tap [[Prepare the proforma]].",
            am: "[[ፕሮፎርማውን ያዘጋጁ]]ን ይንኩ።",
          },
          {
            en: "Want another price? Tap the line and change it.",
            am: "ዋጋ መቀየር ይፈልጋሉ? መስመሩን ነክተው ይቀይሩት።",
          },
          {
            en: "Tap [[Confirm the prices and send]].",
            am: "[[ዋጋዎቹን አረጋግጠው ይላኩ]]ን ይንኩ።",
          },
          {
            en: "Tap [[Telegram]] to send the link there, or [[Copy the customer’s link]].",
            am: "ሊንኩን በቴሌግራም ለመላክ [[ቴሌግራም]]ን፣ ወይም [[የደንበኛውን ሊንክ ይቅዱ]]ን ይንኩ።",
            shot: "proforma-sent",
          },
        ],
      },
      {
        title: { en: "What happens next", am: "ከዚያ በኋላ" },
        points: [
          {
            en: "The customer opens the link, says yes or no, and can print it.",
            am: "ደንበኛው ሊንኩን ከፍቶ ይቀበላል ወይም አይቀበልም። ማተምም ይችላል።",
          },
          {
            en: "Your prices hold for 14 days.",
            am: "ዋጋዎ ለ14 ቀን ይቆያል።",
          },
          {
            en: "When they pay or collect, open it and tap [[Turn it into a sale]].",
            am: "ሲከፍሉ ወይም ሲወስዱ ከፍተው [[ወደ ሽያጭ ይቀይሩት]]ን ይንኩ።",
          },
          {
            en: "Your logo, phone and address go at the top. Set them in ((shop-details|Shop details)).",
            am: "ሎጎዎ፣ ስልክዎና አድራሻዎ ከላይ ይታያሉ። ((shop-details|የሱቅ መረጃ)) ውስጥ ያስገቧቸው።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "On a computer you can also add a [[Delivery charge]] and your terms.",
        am: "በኮምፒውተር [[የማድረሻ ክፍያ]] እና የሽያጭ ሁኔታዎችንም መጨመር ይችላሉ።",
      },
    ],
    next: ["orders", "shop-details"],
    words: "quotation quote offer estimate price list pro forma የዋጋ ማቅረቢያ ዝርዝር",
  },
];
