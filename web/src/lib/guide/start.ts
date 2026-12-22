import type { Topic } from "./types";

/** Opening a shop, finding the way around, and signing in again. */
export const start: Topic[] = [
  {
    slug: "open-a-shop",
    icon: "shop",
    title: { en: "Open your shop", am: "ሱቅ መክፈት" },
    lead: {
      en: "It takes a minute. You need a mobile number and a password.",
      am: "አንድ ደቂቃ ይወስዳል። የሞባይል ቁጥርና የይለፍ ቃል ያስፈልግዎታል።",
    },
    who: "owner",
    parts: [
      {
        steps: [
          {
            en: "Open Suqe on your phone and tap [[Open a new shop]].",
            am: "ሱቄን በስልክዎ ይክፈቱ። [[አዲስ ሱቅ ይክፈቱ]]ን ይንኩ።",
            shot: "open-sign-in",
          },
          {
            en: "Write the shop's name, your own name and your mobile number.",
            am: "የሱቁን ስም፣ ስምዎንና የሞባይል ቁጥርዎን ይጻፉ።",
          },
          {
            en: "Choose a password of at least 8 letters or numbers.",
            am: "ቢያንስ 8 ፊደል ወይም ቁጥር ያለው የይለፍ ቃል ይምረጡ።",
          },
          {
            en: "Tap [[Open the shop]].",
            am: "[[ሱቁን ይክፈቱ]]ን ይንኩ።",
            shot: "open-form",
          },
          {
            en: "If a 6-digit code comes by SMS, write it. The shop then opens by itself.",
            am: "ባለ 6 አሃዝ ኮድ በኤስኤምኤስ ከመጣ ይጻፉት። ሱቁ ራሱ ይከፈታል።",
            shot: "open-code",
          },
          {
            en: "Your shop is ready, with some [[Kinds of goods]] and a [[Walk-in customer]] to start with.",
            am: "ሱቅዎ ዝግጁ ነው። ለመጀመር [[የዕቃ ዓይነቶች]]ና [[አላፊ ደንበኛ]] ተዘጋጅተዋል።",
            shot: "open-ready",
          },
        ],
        tip: {
          en: "You can try Suqe free first. The page where you open the shop says for how long.",
          am: "መጀመሪያ በነጻ መሞከር ይችላሉ። ለምን ያህል ጊዜ እንደሆነ ሱቅ ሲከፍቱ ይታያል።",
        },
      },
      {
        title: { en: "The code did not come?", am: "ኮዱ አልመጣም?" },
        points: [
          {
            en: "Look at the number at the top. If it is wrong, tap [[Change the number]].",
            am: "ከላይ ያለውን ቁጥር ይመልከቱ። ከተሳሳተ [[ቁጥሩን ይቀይሩ]]ን ይንኩ።",
          },
          {
            en: "Wait one minute, then tap [[Send the code again]].",
            am: "አንድ ደቂቃ ይጠብቁ። ከዚያ [[ኮዱን እንደገና ይላኩልኝ]]ን ይንኩ።",
          },
          {
            en: "Still nothing? Call Suqe support.",
            am: "አሁንም ካልመጣ ለሱቄ ድጋፍ ይደውሉ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "You can open the shop on a computer too. Go to {site} and choose [[Create a business account]].",
        am: "በኮምፒውተርም ሱቅ መክፈት ይችላሉ። ወደ {site} ይሂዱ፤ [[የንግድ አካውንት ይክፈቱ]]ን ይምረጡ።",
      },
    ],
    next: ["around", "add-goods"],
    words: "register sign up new account start ምዝገባ መመዝገብ አካውንት መጀመር",
  },
  {
    slug: "around",
    icon: "phone",
    title: { en: "Find your way around", am: "መተግበሪያውን ማወቅ" },
    lead: {
      en: "Five buttons at the bottom take you everywhere.",
      am: "ከታች ያሉት አምስት ቁልፎች ወደ ሁሉም ቦታ ይወስዱዎታል።",
    },
    who: "everyone",
    parts: [
      {
        title: { en: "The five buttons", am: "አምስቱ ቁልፎች" },
        points: [
          {
            en: "[[Home]] shows today's sales and profit, what waits for you, and who owes you.",
            am: "[[መነሻ]] የዛሬን ሽያጭና ትርፍ፣ የሚጠብቅዎትንና ዕዳ ያለባቸውን ያሳያል።",
            shot: "home",
          },
          {
            en: "[[Sales]] is where you sell.",
            am: "[[ሽያጭ]] የሚሸጡበት ነው።",
          },
          {
            en: "[[Stock]] lists your goods, and how many are left of each.",
            am: "[[ክምችት]] ዕቃዎችዎንና ከእያንዳንዱ የቀረውን ብዛት ይዘረዝራል።",
          },
          {
            en: "[[Shop]] is your online shop, with its orders and your proformas.",
            am: "[[ሱቅ]] የኦንላይን ሱቅዎ ነው። ትዕዛዞችና ፕሮፎርማዎች እዚያ አሉ።",
          },
          {
            en: "[[More]] has everything else: customers, purchases, expenses, reports and staff.",
            am: "[[ተጨማሪ]] ሌላውን ሁሉ ይዟል፦ ደንበኞች፣ ግዢ፣ ወጪ፣ ሪፖርትና ሰራተኞች።",
          },
          {
            en: "A red number on a button means something there is waiting for you.",
            am: "በቁልፍ ላይ ቀይ ቁጥር ካለ፣ እዚያ የሚጠብቅዎ ነገር አለ።",
          },
          {
            en: "Workers see only the buttons for their own work.",
            am: "ሰራተኞች የስራቸውን ቁልፎች ብቻ ያያሉ።",
          },
        ],
      },
      {
        title: { en: "Your first steps", am: "የመጀመሪያ ደረጃዎች" },
        points: [
          {
            en: "In a new shop, [[Home]] has a list called [[Getting started]]. Do its steps from the top.",
            am: "በአዲስ ሱቅ [[መነሻ]] ላይ [[ለመጀመር]] የሚል ዝርዝር አለ። ከላይ ጀምረው ይስሩ።",
            shot: "first-steps",
          },
          {
            en: "Each step gets a tick when it is done.",
            am: "የተሰራ ደረጃ ምልክት ያገኛል።",
          },
          {
            en: "You can put the list away, and find it again in [[More]].",
            am: "ዝርዝሩን መደበቅ ይችላሉ። በ[[ተጨማሪ]] ውስጥ መልሰው ያገኙታል።",
          },
        ],
      },
      {
        title: { en: "Language and calendar", am: "ቋንቋና የቀን አቆጣጠር" },
        steps: [
          {
            en: "Open [[More]] and tap [[Language]]. Choose English or አማርኛ.",
            am: "[[ተጨማሪ]]ን ከፍተው [[ቋንቋ]]ን ይንኩ። አማርኛ ወይም English ይምረጡ።",
          },
          {
            en: "Tap [[Calendar]] to have dates in the [[Ethiopian]] or the [[Gregorian]] calendar.",
            am: "[[የቀን አቆጣጠር]]ን ይንኩ። [[የኢትዮጵያ]] ወይም [[የፈረንጅ (ግሪጎሪያን)]] ይምረጡ።",
          },
        ],
      },
      {
        title: { en: "When you are stuck", am: "ሲቸገሩ" },
        points: [
          {
            en: "Open [[More]] and tap [[How to use Suqe]]. It brings you back to this guide.",
            am: "[[ተጨማሪ]]ን ከፍተው [[የአጠቃቀም መመሪያ]]ን ይንኩ። ወደዚህ መመሪያ ይመልስዎታል።",
            shot: "more-help",
          },
          {
            en: "A question mark beside a word explains it in a few lines.",
            am: "ከቃል ጎን ያለ የጥያቄ ምልክት ቃሉን በአጭሩ ያብራራል።",
          },
          {
            en: "To talk to somebody, look under [[Help]] in [[More]] for Suqe support.",
            am: "ሰው ለማነጋገር የሱቄን ድጋፍ በ[[ተጨማሪ]] ውስጥ [[እገዛ]] ስር ያገኛሉ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "On a computer the same sections are in a list on the left.",
        am: "በኮምፒውተር እነዚሁ ክፍሎች በግራ በኩል ይዘረዘራሉ።",
      },
    ],
    next: ["add-goods", "sell"],
    words: "menu tabs buttons language calendar amharic help support ቋንቋ አማርኛ ቀን መቁጠሪያ እገዛ ድጋፍ እርዳታ",
  },
  {
    slug: "sign-in",
    icon: "lock",
    title: { en: "Sign in, or choose a new password", am: "መግባትና አዲስ የይለፍ ቃል" },
    lead: {
      en: "Your mobile number and password open your shop on any phone or computer.",
      am: "የሞባይል ቁጥርዎና የይለፍ ቃልዎ ሱቅዎን በማንኛውም ስልክ ወይም ኮምፒውተር ይከፍታሉ።",
    },
    who: "everyone",
    parts: [
      {
        title: { en: "Sign in", am: "መግባት" },
        steps: [
          {
            en: "Write your mobile number.",
            am: "የሞባይል ቁጥርዎን ይጻፉ።",
          },
          {
            en: "Write your password. The eye beside it shows what you wrote.",
            am: "የይለፍ ቃልዎን ይጻፉ። ከጎኑ ያለው ዓይን የጻፉትን ያሳያል።",
          },
          {
            en: "Tap [[Sign in]].",
            am: "[[ይግቡ]]ን ይንኩ።",
          },
        ],
        tip: {
          en: "Signing in needs the internet. After that you can sell without it.",
          am: "ለመግባት ኢንተርኔት ያስፈልጋል። ከገቡ በኋላ ያለ ኢንተርኔትም መሸጥ ይችላሉ።",
        },
      },
      {
        title: { en: "You forgot your password", am: "የይለፍ ቃልዎን ከረሱ" },
        steps: [
          {
            en: "On the first page, tap [[Forgot your password?]].",
            am: "በመጀመሪያው ገጽ [[የይለፍ ቃልዎን ረሱ?]] የሚለውን ይንኩ።",
            shot: "sign-in-forgot",
          },
          {
            en: "Write your mobile number and tap [[Send the code]].",
            am: "የሞባይል ቁጥርዎን ጽፈው [[ኮዱን ይላኩልኝ]]ን ይንኩ።",
          },
          {
            en: "Write the 6-digit code from the SMS, then a new password.",
            am: "በኤስኤምኤስ የመጣውን ባለ 6 አሃዝ ኮድ፣ ከዚያ አዲስ የይለፍ ቃል ይጻፉ።",
          },
          {
            en: "Tap [[Save the new password]]. You are signed in.",
            am: "[[አዲሱን የይለፍ ቃል ያስቀምጡ]]ን ይንኩ። ከዚያ ይገባሉ።",
          },
        ],
        careful: {
          en: "The code is for you alone. Nobody from Suqe will ever ask you for it.",
          am: "ኮዱ የእርስዎ ብቻ ነው። ከሱቄ ማንም ሰው ኮዱን አይጠይቅዎትም።",
        },
      },
      {
        title: { en: "You work in somebody's shop", am: "በሌላ ሰው ሱቅ የሚሰሩ ከሆነ" },
        steps: [
          {
            en: "Ask the owner to add you. They get a 6-digit code to give you.",
            am: "ባለቤቱ እንዲጨምሩዎት ይጠይቁ። ለእርስዎ የሚሰጡት ባለ 6 አሃዝ ኮድ ያገኛሉ።",
          },
          {
            en: "On the first page, tap [[I have a code]].",
            am: "በመጀመሪያው ገጽ [[ኮድ አለኝ]]ን ይንኩ።",
          },
          {
            en: "Write your phone number, the code, your name and a password.",
            am: "ስልክ ቁጥርዎን፣ ኮዱን፣ ስምዎንና የይለፍ ቃል ይጻፉ።",
          },
          {
            en: "Tap [[Continue]].",
            am: "[[ይቀጥሉ]]ን ይንኩ።",
          },
        ],
      },
    ],
    next: ["around", "stay-safe"],
    words: "login log in password forgot reset code ሎግኢን ፓስወርድ ኮድ ረሳሁ",
  },
];
