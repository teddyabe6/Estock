import type { Text, Topic } from "./types";

/** Who works in the shop, where, and by which rules. */
export const team: Topic[] = [
  {
    slug: "workers",
    icon: "team",
    title: { en: "Add a worker", am: "ሰራተኛ መጨመር" },
    lead: {
      en: "Each worker signs in on their own phone. You see who sold what.",
      am: "እያንዳንዱ ሰራተኛ በራሱ ስልክ ይገባል። ማን ምን እንደሸጠ ያያሉ።",
    },
    who: "owner",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Staff]], and tap [[Add a worker]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ሰራተኞች]]ን ከፍተው [[ሰራተኛ ይጨምሩ]]ን ይንኩ።",
          },
          {
            en: "Write their name and phone number.",
            am: "ስማቸውንና ስልክ ቁጥራቸውን ይጻፉ።",
          },
          {
            en: "Choose what they do, and which branch they work in.",
            am: "ስራቸውንና የሚሰሩበትን ቅርንጫፍ ይምረጡ።",
            shot: "worker-form",
          },
          {
            en: "Tap [[Add, and get the code]].",
            am: "[[ይጨምሩ፣ ኮዱንም ያግኙ]]ን ይንኩ።",
          },
          {
            en: "Give them the code. [[Copy the message]] copies it with what to do.",
            am: "ኮዱን ይስጧቸው። [[መልዕክቱን ይቅዱ]] ኮዱን ከሚያደርጉት ጋር ይቀዳል።",
            shot: "worker-code",
          },
          {
            en: "On their phone they open Suqe, tap [[I have a code]] and write their number and the code.",
            am: "በስልካቸው ሱቄን ከፍተው [[ኮድ አለኝ]]ን ይነካሉ። ቁጥራቸውንና ኮዱን ይጽፋሉ።",
          },
        ],
        tip: {
          en: "The code works for 7 days.",
          am: "ኮዱ ለ7 ቀን ይሰራል።",
        },
      },
      {
        title: { en: "What each one can do", am: "ማን ምን ማድረግ ይችላል" },
        roles: true,
      },
      {
        title: { en: "A worker forgot their password", am: "ሰራተኛ የይለፍ ቃሉን ሲረሳ" },
        steps: [
          {
            en: "Open [[Staff]] and tap their name.",
            am: "[[ሰራተኞች]]ን ከፍተው ስማቸውን ይንኩ።",
          },
          {
            en: "Tap [[Give a new code]]. It works until tomorrow.",
            am: "[[አዲስ ኮድ ይስጡ]]ን ይንኩ። እስከ ነገ ይሰራል።",
          },
          {
            en: "They tap [[I have a code]] and choose a new password.",
            am: "[[ኮድ አለኝ]]ን ነክተው አዲስ የይለፍ ቃል ይመርጣሉ።",
          },
        ],
      },
    ],
    computer: [
      {
        en: "When a worker leaves, stop them signing in: on a computer, open [[Settings]], find them under [[Team]] and tap [[Disable]].",
        am: "ሰራተኛ ሲለቅ እንዳይገባ ያድርጉ፦ በኮምፒውተር [[ቅንብሮች]]ን ከፍተው [[ሰራተኞች]] ስር ስሙ አጠገብ [[ያግዱ]]ን ይንኩ።",
      },
    ],
    next: ["branches", "stay-safe"],
    words: "staff employee user role permission manager cashier code invite ሰራተኛ ሻጭ ስራ አስኪያጅ ፈቃድ",
  },
  {
    slug: "branches",
    icon: "shop",
    title: { en: "More than one branch", am: "ከአንድ በላይ ቅርንጫፍ" },
    lead: {
      en: "Each branch has its own stock, and one can ask another for goods.",
      am: "እያንዳንዱ ቅርንጫፍ የራሱ ክምችት አለው። አንዱ ከሌላው ዕቃ መጠየቅ ይችላል።",
    },
    who: "stock",
    parts: [
      {
        title: { en: "Open a branch", am: "ቅርንጫፍ መክፈት" },
        intro: { en: "For the owner.", am: "ለባለቤቱ።" },
        steps: [
          {
            en: "Open [[More]], then [[Branches]], and tap [[Add a branch]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[ቅርንጫፎች]]ን ከፍተው [[ቅርንጫፍ ይጨምሩ]]ን ይንኩ።",
          },
          {
            en: "Write its name and tap [[Open the branch]].",
            am: "ስሙን ጽፈው [[ቅርንጫፉን ይክፈቱ]]ን ይንኩ።",
          },
          {
            en: "Tap [[Count now]] and write what is on its shelves.",
            am: "[[አሁን ይቁጠሩ]]ን ነክተው በመደርደሪያው ያለውን ይጻፉ።",
          },
        ],
      },
      {
        title: { en: "Ask another branch for goods", am: "ከሌላ ቅርንጫፍ ዕቃ መጠየቅ" },
        steps: [
          {
            en: "Tap [[Stock]], [[Update stock]], then [[Move between branches]].",
            am: "[[ክምችት]]ን፣ [[ክምችት ይመዝግቡ]]ን፣ ከዚያ [[በቅርንጫፎች መካከል ማዘዋወር]]ን ይንኩ።",
          },
          {
            en: "Tap [[Ask for stock]]. Choose the branch, the item and how many.",
            am: "[[ክምችት ይጠይቁ]]ን ይንኩ። ቅርንጫፉን፣ ዕቃውንና ብዛቱን ይምረጡ።",
          },
          {
            en: "Tap [[Send the request]].",
            am: "[[ጥያቄውን ይላኩ]]ን ይንኩ።",
          },
          {
            en: "The owner opens the same page and taps [[Allow]].",
            am: "ባለቤቱ ያንኑ ገጽ ከፍተው [[ይፍቀዱ]]ን ይነካሉ።",
            shot: "branch-allow",
          },
          {
            en: "When the goods are in your hands, tap [[Take it]]. Both branches change at once.",
            am: "ዕቃው እጅዎ ሲገባ [[ይቀበሉ]]ን ይንኩ። የሁለቱም ክምችት ወዲያው ይቀየራል።",
          },
        ],
      },
      {
        title: { en: "Send goods to a branch", am: "ወደ ቅርንጫፍ ዕቃ መላክ" },
        steps: [
          {
            en: "On the same page, tap [[Send stock]].",
            am: "በዚያው ገጽ [[ክምችት ይላኩ]]ን ይንኩ።",
          },
          {
            en: "Choose where it goes and what, then tap [[Send it now]].",
            am: "የሚሄድበትንና ዕቃውን መርጠው [[አሁን ይላኩት]]ን ይንኩ።",
          },
          {
            en: "When it gets there, somebody taps [[It arrived]].",
            am: "ሲደርስ እዚያ ያለ ሰው [[ደርሷል]]ን ይነካል።",
          },
        ],
      },
    ],
    next: ["see-stock", "workers"],
    words: "branch store location transfer move warehouse መጋዘን ቦታ ማዘዋወር ማስተላለፍ",
  },
  {
    slug: "shop-details",
    icon: "settings",
    title: { en: "Shop details, logo and rules", am: "የሱቅ መረጃ፣ ሎጎና ደንቦች" },
    lead: {
      en: "What is printed on your receipts and proformas, and the rules your workers follow.",
      am: "በደረሰኝና በፕሮፎርማ ላይ የሚታተመው፣ ሰራተኞች የሚከተሏቸው ደንቦችም።",
    },
    who: "owner",
    parts: [
      {
        steps: [
          {
            en: "Open [[More]], then [[Shop details]].",
            am: "[[ተጨማሪ]]ን፣ ከዚያ [[የሱቅ መረጃ]]ን ይክፈቱ።",
          },
          {
            en: "Tap [[Add logo]] and choose a picture. It goes on receipts, proformas and your online shop.",
            am: "[[ሎጎ ይጨምሩ]]ን ነክተው ምስል ይምረጡ። በደረሰኝ፣ በፕሮፎርማና በኦንላይን ሱቅዎ ላይ ይታያል።",
            shot: "details",
          },
          {
            en: "Check the name, phone number, address and TIN.",
            am: "ስሙን፣ ስልኩን፣ አድራሻውንና TIN ቁጥሩን ያረጋግጡ።",
          },
          {
            en: "Set the rules below, then tap [[Save]].",
            am: "ከታች ያሉትን ደንቦች ይወስኑ። ከዚያ [[ያስቀምጡ]]ን ይንኩ።",
            shot: "details-rules",
          },
        ],
      },
      {
        title: { en: "The rules", am: "ደንቦቹ" },
        points: [
          {
            en: "[[Most discount staff can give (%)]]: how far below the price a worker may go on a proforma.",
            am: "[[ሠራተኞች ሊሰጡ የሚችሉት ከፍተኛ ቅናሽ (%)]]፦ ሰራተኛ በፕሮፎርማ ላይ ሊቀንስ የሚችለው።",
          },
          {
            en: "[[A credit sale needs a customer]]: keep this on. Without a name you cannot collect.",
            am: "[[የዱቤ ሽያጭ የደንበኛ ስም ይፈልጋል]]፦ እንደበራ ይተዉት። ስም ከሌለ መሰብሰብ አይቻልም።",
          },
          {
            en: "[[Hide sold-out items in the online shop]]: customers see only what you have.",
            am: "[[ያለቁ ዕቃዎችን በኦንላይን ሱቁ ይደብቁ]]፦ ደንበኞች ያለዎትን ብቻ ያያሉ።",
          },
          {
            en: "[[Show related items at the till]]: after each item, the till shows what goes with it.",
            am: "[[አብረው የሚሄዱ ዕቃዎችን በሽያጭ ገጹ ያሳዩ]]፦ ዕቃ ሲጨምሩ አብሮት የሚሄደው ይታያል።",
          },
        ],
      },
    ],
    next: ["proforma", "sell", "workers"],
    words: "settings logo tin tax address phone business vat ቅንብር ሎጎ ታክስ አድራሻ ቲን",
  },
];

/**
 * What each role may do, for the table under "Add a worker": the server's
 * DEFAULT_ROLE_PERMISSIONS (backend/app/core/permissions.py) in the words of
 * a shop. `npm run check:guide` holds the two together.
 */
export const ROLE_NAMES = {
  owner: { en: "Owner", am: "ባለቤት" },
  manager: { en: "Manager", am: "ስራ አስኪያጅ" },
  salesperson: { en: "Salesperson", am: "ሻጭ" },
  stock_user: { en: "Stock keeper", am: "ዕቃ ጠባቂ" },
} satisfies Record<string, Text>;

export type Role = keyof typeof ROLE_NAMES;

export type RoleJob = Text & {
  /** Who may do it. */
  roles: Role[];
  /** What the server asks for each of these. */
  needs: string[];
};

const ALL: Role[] = ["owner", "manager", "salesperson", "stock_user"];
const SELLING: Role[] = ["owner", "manager", "salesperson"];
const STOCK: Role[] = ["owner", "manager", "stock_user"];
const RUNNING: Role[] = ["owner", "manager"];
const OWNER: Role[] = ["owner"];

export const ROLE_JOBS: RoleJob[] = [
  { en: "Sell, and take payments on credit", am: "መሸጥና የዱቤ ክፍያ መቀበል", roles: SELLING, needs: ["sale:create", "credit:payment"] },
  { en: "Save customers", am: "ደንበኛ መመዝገብ", roles: SELLING, needs: ["customer:manage"] },
  { en: "Remind customers who owe, write down old debts", am: "ዕዳ ያለባቸውን ማስታወስና የቆየ ዱቤ መጻፍ", roles: SELLING, needs: ["credit:followup", "credit:create"] },
  { en: "See how much stock is left", am: "የቀረውን ክምችት ማየት", roles: ALL, needs: ["stock:view"] },
  { en: "Count the five items the app picks each day", am: "መተግበሪያው በየቀኑ የሚመርጣቸውን 5 ዕቃዎች መቁጠር", roles: ALL, needs: ["stock:view"] },
  { en: "Write down an expense", am: "ወጪ መመዝገብ", roles: ALL, needs: ["expense:create"] },
  { en: "Count stock, move it, write off broken goods", am: "ክምችት መቁጠር፣ ማዘዋወርና የተበላሸውን መመዝገብ", roles: STOCK, needs: ["stock:adjust", "stock:count", "stock:transfer"] },
  { en: "Add goods and change prices", am: "ዕቃ ማስገባትና ዋጋ መቀየር", roles: RUNNING, needs: ["product:manage"] },
  { en: "Buy stock, and see what it cost", am: "ዕቃ መግዛትና የግዢ ዋጋ ማየት", roles: RUNNING, needs: ["purchase:create", "cost:view"] },
  { en: "Take goods back, or cancel a sale", am: "ተመላሽ መቀበልና ሽያጭ መሰረዝ", roles: RUNNING, needs: ["sale:refund", "sale:void"] },
  { en: "Online shop, orders and proformas", am: "ኦንላይን ሱቅ፣ ትዕዛዝና ፕሮፎርማ", roles: RUNNING, needs: ["shop:view", "quotation:manage"] },
  { en: "Close the day, see sales and profit", am: "ቀኑን መዝጋት፣ ሽያጭና ትርፍ ማየት", roles: RUNNING, needs: ["report:sales", "report:profit"] },
  { en: "Allow goods to leave for another branch", am: "ዕቃ ወደ ሌላ ቅርንጫፍ እንዲሄድ መፍቀድ", roles: OWNER, needs: ["stock:transfer_approve"] },
  { en: "Say which accounts customers pay into", am: "ደንበኞች የሚከፍሉበትን ሂሳብ መጻፍ", roles: OWNER, needs: ["settings:manage"] },
  { en: "Add workers and branches, set the rules, pay for Suqe", am: "ሰራተኛና ቅርንጫፍ መጨመር፣ ደንብ መወሰን፣ ለሱቄ መክፈል", roles: OWNER, needs: ["user:manage", "branch:manage", "business:manage"] },
];
