import type { Topic } from "./types";

/** Paying for Suqe, using it on a computer, and keeping the shop safe. */
export const account: Topic[] = [
  {
    slug: "pay-for-suqe",
    icon: "expenses",
    title: { en: "Pay for Suqe", am: "ለሱቄ መክፈል" },
    lead: {
      en: "When the free months end, choose a plan and send us the slip.",
      am: "ነጻው ጊዜ ሲያልቅ ጥቅል ይምረጡና የከፈሉበትን ደረሰኝ ይላኩልን።",
    },
    who: "owner",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Subscription]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የሱቄ ክፍያ]]ን ይክፈቱ።",
          },
          {
            en: "Choose how long to pay for, like 1 month or 1 year.",
            am: "ለምን ያህል ጊዜ እንደሚከፍሉ ይምረጡ፣ ለምሳሌ ለ1 ወር ወይም ለ1 ዓመት።",
            shot: "plan",
          },
          {
            en: "Find the plan that suits your shop and tap [[Choose this plan]].",
            am: "ለሱቅዎ የሚሆነውን ጥቅል አግኝተው [[ይህን ጥቅል ይምረጡ]]ን ይንኩ።",
          },
          {
            en: "Send the money to one of the accounts shown there. [[Copy]] copies the number.",
            am: "ገንዘቡን እዚያ ከሚታዩት ሂሳቦች ወደ አንዱ ይላኩ። [[ይቅዱ]] ቁጥሩን ይቀዳል።",
          },
          {
            en: "Tap [[Take a photo]] for a bank slip, or [[From your photos]] for a telebirr screenshot.",
            am: "ለባንክ ደረሰኝ [[ፎቶ ያንሱ]]ን፣ ለቴሌብር የስክሪን ፎቶ [[ከፎቶዎችዎ]]ን ይንኩ።",
          },
          {
            en: "Tap [[Send the slip]]. We check it and tell you, usually in less than a day.",
            am: "[[ደረሰኙን ይላኩ]]ን ይንኩ። አይተን እንነግርዎታለን፣ ብዙ ጊዜ ከአንድ ቀን በታች ነው።",
            shot: "plan-pay",
          },
        ],
        careful: {
          en: "Pay only into an account shown on this page in the app.",
          am: "የሚከፍሉት በመተግበሪያው ውስጥ በዚህ ገጽ ላይ ወደሚታይ ሂሳብ ብቻ ነው።",
        },
      },
      {
        title: { en: "If the time runs out", am: "ጊዜው ካለቀ" },
        points: [
          {
            en: "In the last week of the free months, Suqe tells you how many days are left.",
            am: "በነጻው ጊዜ የመጨረሻ ሳምንት፣ ስንት ቀን እንደቀረ ሱቄ ይነግርዎታል።",
          },
          {
            en: "Once you have paid, [[Subscription]] says until when.",
            am: "ከከፈሉ በኋላ [[የሱቄ ክፍያ]] እስከ መቼ እንደከፈሉ ያሳያል።",
          },
          {
            en: "Nothing is deleted. You can still see everything.",
            am: "ምንም አይጠፋም። ሁሉንም ማየት ይችላሉ።",
          },
          {
            en: "To sell again, pay. It opens as soon as the payment is checked.",
            am: "እንደገና ለመሸጥ ይክፈሉ። ክፍያው እንደተረጋገጠ ይከፈታል።",
          },
        ],
      },
    ],
    next: ["stay-safe", "on-a-computer"],
    words: "subscription plan trial free month year price renew expired read only ጥቅል ነጻ ሙከራ ክፍያ ማደስ",
  },
  {
    slug: "on-a-computer",
    icon: "computer",
    title: { en: "Suqe on a computer", am: "ሱቄ በኮምፒውተር" },
    lead: {
      en: "The same shop on a bigger screen. What you do on one shows on the other.",
      am: "ያው ሱቅ በትልቅ ስክሪን። በአንዱ የሠሩት በሌላውም ይታያል።",
    },
    who: "everyone",
    parts: [
      {
        steps: [
          {
            en: "Open a browser and go to {site}.",
            am: "ብራውዘር ከፍተው ወደ {site} ይሂዱ።",
          },
          {
            en: "Sign in with the same mobile number and password as on your phone.",
            am: "በስልክዎ በሚጠቀሙበት የሞባይል ቁጥርና የይለፍ ቃል ይግቡ።",
          },
          {
            en: "Everything is in the list on the left. አማርኛ and English are at the foot of it.",
            am: "ሁሉም በግራ በኩል ባለው ዝርዝር ውስጥ አለ። ቋንቋው ከግርጌው ይቀየራል።",
          },
        ],
      },
      {
        title: { en: "Better on a computer", am: "በኮምፒውተር የሚሻለው" },
        points: [
          {
            en: "((add-goods|Bring in all your goods)) from an Excel list.",
            am: "((add-goods|ዕቃዎችዎን በሙሉ)) ከኤክሴል ዝርዝር ማስገባት።",
          },
          {
            en: "((receipts|Print a receipt)), or a proforma.",
            am: "((receipts|ደረሰኝ)) ወይም ፕሮፎርማ ማተም።",
          },
          {
            en: "((reports|Take your sales, stock and credit out)) as files for Excel.",
            am: "((reports|ሽያጭ፣ ክምችትና ዱቤ)) ለኤክሴል በፋይል ማውጣት።",
          },
          {
            en: "((workers|Stop a worker)) who has left from signing in.",
            am: "((workers|የለቀቀ ሰራተኛ)) እንዳይገባ ማድረግ።",
          },
        ],
        tip: {
          en: "At the till, a barcode scanner on a USB cable works straight away.",
          am: "በዩኤስቢ የሚሰካ የባርኮድ ማንበቢያ በሽያጭ ገጹ ወዲያው ይሰራል።",
        },
      },
    ],
    next: ["add-goods", "receipts", "reports"],
    words: "web website browser laptop desktop pc print export ኮምፒውተር ላፕቶፕ ብራውዘር ማተም",
  },
  {
    slug: "stay-safe",
    icon: "lock",
    title: { en: "Keep your shop safe", am: "ሱቅዎን መጠበቅ" },
    lead: {
      en: "Your sales and your customers' debts are here. A few habits keep them yours.",
      am: "ሽያጭዎና የደንበኞችዎ ዕዳ እዚህ አለ። ጥቂት ልማዶች ይጠብቋቸዋል።",
    },
    who: "everyone",
    parts: [
      {
        title: { en: "Every day", am: "በየቀኑ" },
        points: [
          {
            en: "Never give your password to a worker. ((workers|Add them)) with their own number instead.",
            am: "የይለፍ ቃልዎን ለሰራተኛ አይስጡ። በራሳቸው ቁጥር ((workers|ይጨምሯቸው))።",
          },
          {
            en: "Do workers share one phone? Each taps [[Sign out]] when they finish.",
            am: "ሰራተኞች አንድ ስልክ ይጋራሉ? እያንዳንዱ ሲጨርስ [[ይውጡ]]ን ይንካ።",
          },
          {
            en: "Suqe never asks for your password or a code, by phone or on Telegram.",
            am: "ሱቄ በስልክም ሆነ በቴሌግራም የይለፍ ቃል ወይም ኮድ አይጠይቅም።",
          },
        ],
      },
      {
        title: { en: "Your phone is lost or stolen", am: "ስልክዎ ከጠፋ ወይም ከተሰረቀ" },
        points: [
          {
            en: "On another phone, ((sign-in|choose a new password)). The lost phone is signed out at once.",
            am: "በሌላ ስልክ ((sign-in|አዲስ የይለፍ ቃል ይምረጡ))። የጠፋው ስልክ ወዲያው ይወጣል።",
          },
          {
            en: "Your records are not lost. Sign in on a new phone and they are all there.",
            am: "መዝገቦችዎ አልጠፉም። በአዲስ ስልክ ሲገቡ ሁሉም እዚያ አሉ።",
          },
          {
            en: "Only sales made ((offline|without internet)) and never sent stay on the old phone.",
            am: "((offline|ያለ ኢንተርኔት)) ተሸጠው ያልተላኩ ሽያጮች ብቻ በድሮው ስልክ ይቀራሉ።",
          },
        ],
      },
      {
        title: { en: "Updating the app", am: "መተግበሪያውን ማደስ" },
        points: [
          {
            en: "When Suqe says a new version is ready, put it in over the old one.",
            am: "አዲስ ሱቄ ደርሷል ሲልዎት በድሮው ላይ ይጫኑት።",
          },
          {
            en: "Do not remove the old one first. Sales still waiting would go with it.",
            am: "የድሮውን መጀመሪያ አያጥፉ። ያልተላኩ ሽያጮች አብረው ይጠፋሉ።",
          },
        ],
      },
      {
        title: { en: "Leaving Suqe", am: "ሱቄን መተው" },
        points: [
          {
            en: "[[Delete your account]] is at the very end of [[More]].",
            am: "[[መለያዎን ይሰርዙ]] የሚለው በ[[ተጨማሪ]] መጨረሻ ላይ ነው።",
          },
          {
            en: "If you are the only owner, the shop is deleted 30 days later. Until then you can change your mind.",
            am: "ብቸኛ ባለቤት ከሆኑ ሱቁ ከ30 ቀን በኋላ ይሰረዛል። እስከዚያ ሐሳብዎን መቀየር ይችላሉ።",
          },
        ],
      },
    ],
    next: ["sign-in", "workers"],
    words: "security password lost stolen phone hack scam fraud update delete account ደህንነት ስርቆት ስልክ ጠፋብኝ ተሰረቀብኝ ማጭበርበር ማጥፋት",
  },
];
