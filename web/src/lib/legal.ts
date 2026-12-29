/**
 * The privacy policy, the terms of use and the account-deletion help, in
 * English and Amharic.
 *
 * Kept here rather than in am.ts: these are documents, read as a whole, not
 * labels on a screen, and some sentences cannot keep to twelve words without
 * losing what they promise. They are still written short and plain, for
 * somebody who left school after grade 10.
 *
 * A first draft, written from what the product really does (what it keeps,
 * who sees it, how deletion works). A lawyer should read both languages
 * before launch; see docs/deploy.md.
 *
 * The operator's name and support contact come from the platform console
 * (GET /app/about), so a new phone number needs no release.
 */

import type { About } from "@/lib/api";
import type { Language } from "@/lib/language";
import { localPhone } from "@/lib/phone";

export type LegalSection = { heading: string; paragraphs: string[] };
export type LegalDocument = { title: string; updated: string; sections: LegalSection[] };

/** Days between a shop's only owner asking and the shop being erased (GRACE_DAYS on the server). */
export const GRACE_DAYS = 30;
/** How long a backup copy is kept before it is replaced (BACKUP_KEEP_DAYS in deploy/.env). */
export const BACKUP_DAYS = 14;

const UPDATED: Record<Language, string> = {
  en: "Last updated: 29 December 2026",
  am: "ለመጨረሻ ጊዜ የተሻሻለው፦ ታህሳስ 20 ቀን 2019 ዓ.ም.",
};

function operator(about: About | null): string {
  return about?.operator_name || "Suqe";
}

/** "call 0911 22 33 44, Telegram @suqe_support or email help@…", from the console. */
function contact(about: About | null, language: Language): string {
  const support = about?.support;
  const parts: string[] = [];
  if (support?.phone) parts.push(localPhone(support.phone));
  if (support?.telegram) parts.push(`Telegram @${support.telegram}`);
  if (support?.email) parts.push(support.email);
  if (!parts.length) {
    return language === "am" ? "በመተግበሪያው ውስጥ ያለው የሱቄ ድጋፍ" : "Suqe support, through the app";
  }
  return parts.join(language === "am" ? "፣ " : ", ");
}

function fill(text: string, about: About | null, language: Language): string {
  return text
    .replaceAll("{operator}", operator(about))
    .replaceAll("{contact}", contact(about, language))
    .replaceAll("{days}", String(GRACE_DAYS))
    .replaceAll("{backup_days}", String(BACKUP_DAYS));
}

function filled(doc: LegalDocument, about: About | null, language: Language): LegalDocument {
  return {
    title: doc.title,
    updated: doc.updated,
    sections: doc.sections.map((section) => ({
      heading: fill(section.heading, about, language),
      paragraphs: section.paragraphs.map((p) => fill(p, about, language)),
    })),
  };
}

// --------------------------------------------------------------------------- //
// Privacy policy
// --------------------------------------------------------------------------- //

const PRIVACY: Record<Language, LegalDocument> = {
  en: {
    title: "Privacy policy",
    updated: UPDATED.en,
    sections: [
      {
        heading: "Who we are",
        paragraphs: [
          "{operator} runs Suqe (ሱቄ), an app for running a shop: sales, stock, credit, proformas and an online shop.",
          "This policy says what we keep about you, why we keep it, and what you can ask of us.",
          "Questions: {contact}.",
        ],
      },
      {
        heading: "What we keep",
        paragraphs: [
          "Your account: your name, your phone number, your email if you gave one, and your password. We keep the password only in a scrambled form that cannot be read back.",
          "Your shop's records: products, prices, stock, sales, purchases, expenses, customers, suppliers, credit, proformas, and the files you add, such as your logo and product photos.",
          "From buyers who use an online shop or the marketplace: the name, phone number, delivery place and message they type in.",
          "From a customer who opens the page a shop sent them about their credit: when they last opened it, and what they type there, which is the number of a payment and how much it was.",
          "To keep accounts safe: the internet address (IP) that signs in, the codes we send by SMS (kept scrambled), and a record of important actions, such as a price change or a cancelled sale.",
          "Apart from the payment check below, we take nothing from your phone: not your location, and not your contacts. We see a photo only when you choose one and send it.",
        ],
      },
      {
        // What the owner's app does (docs/payment-check.md, "What leaves the phone").
        heading: "The payment check, only if you turn it on",
        paragraphs: [
          "A shop's owner can let the owner's app read the messages that the banks they choose send to their phone. It is off until the owner turns it on, and one switch turns it off.",
          "The app opens a message only if one of those banks sent it. When the message says that money came in, the app sends us how much, the bank, the payer's name and the last four digits of their number, the payment number and the time.",
          "Your balance, the message itself and messages from anybody else stay on your phone. If the app cannot read one of the bank's messages, you may choose to show it to our support. Its names and numbers are hidden first.",
          "The shop sees this money beside its sales. When it was for a sale, or for what a customer owes, the payer's name stays with that payment, and the shop can know the next one from the same person. When nobody finds what it was for, we forget who paid after 90 days. When the owner says the money is not the shop's, we forget who paid at once.",
        ],
      },
      {
        // What goes to Telegram and what is kept (docs/evening-message.md).
        heading: "The evening message, only if you connect Telegram",
        paragraphs: [
          "An owner or a manager can have the day's answer sent to their own Telegram every evening. Nothing goes there until they connect it, and they can stop it or disconnect it at any time.",
          "The message has the name of the shop and its branches, the day's sums, and the names of goods. It never names a customer or a worker.",
          "It goes through Telegram, a company outside Ethiopia, and stays in your chat until you delete it there. Telegram's own privacy policy says what it does with messages. Whoever can open your Telegram can read it.",
          "Of your Telegram we keep the number of the chat, the name you use there, and when and in which language you want the message. We do not see your Telegram phone number or your contacts, and we do not keep what you write to our bot.",
          "When you disconnect, leave the shop or delete your account, we delete all of this at once.",
        ],
      },
      {
        heading: "Why we keep it",
        paragraphs: [
          "To give you the service: to sign you in, keep your records, and show them to your team.",
          "To send the SMS codes that prove a phone number is yours.",
          "To help you when you contact support, and to charge for your plan.",
          "To keep the service safe, and to follow the law.",
          "We do not sell your data, and we do not show you advertisements.",
        ],
      },
      {
        heading: "Who can see it",
        paragraphs: [
          "Your team sees what their role allows. The owner decides who joins and what each person may do.",
          "Suqe support looks at a shop only to help it. They can look but cannot change anything, and every visit is written in the shop's own history.",
          "Buyers see only what a shop puts in its online shop, and the proformas sent to them.",
          "A customer who buys on credit sees a page of their own, if the shop sends them its link: what they took, what they paid, what is left and where to pay. Whoever has the link can open that page. The shop can close it at any time.",
          "Companies that help us run the service: the computers (servers) we rent, and the SMS company that delivers codes, which receives the phone number and the message. When we send email, it goes through an email company. Telegram carries the evening message, if you connect it.",
          "Government authorities, only when Ethiopian law requires it.",
        ],
      },
      {
        heading: "Your shop's customers",
        paragraphs: [
          "A shop's records about its own customers and suppliers belong to the shop. The shop decides what to keep, and must have the right to keep it.",
          "We keep those records for the shop, and use them only to give the shop the service.",
          "A shop writes to its customers from its own phone. The app prepares the words. We send a shop's customers nothing ourselves.",
          "Are you a shop's customer? To see, correct or delete what it keeps about you, ask the shop first. If that does not help, ask us: {contact}.",
        ],
      },
      {
        heading: "How long we keep it",
        paragraphs: [
          "As long as your account is open.",
          "When somebody who works in a shop deletes their account, it is deleted at once. Their name stays on the sales and records they made, because those are the shop's records.",
          "When a shop's only owner deletes their account, the shop and everything in it is erased {days} days later. Until then, the owner can change their mind.",
          "Backup copies, kept to recover from accidents, are replaced within {backup_days} days.",
          "We keep a short record that a shop was erased, with the invoices for what it paid us, because the law requires us to keep our own accounts.",
        ],
      },
      {
        heading: "How we protect it",
        paragraphs: [
          "Connections to Suqe are encrypted (HTTPS).",
          "Passwords and SMS codes are stored scrambled.",
          "Each shop's records are kept apart from every other shop's.",
          "No system is perfectly safe. If something puts your data at risk, we will tell you.",
        ],
      },
      {
        heading: "What you can ask",
        paragraphs: [
          "Under Ethiopia's Personal Data Protection Proclamation (No. 1321/2024), you can ask to see what we keep about you, to correct it, or to delete it.",
          "You can change most of it yourself in the app, and delete your account under More.",
          "For anything else, contact us: {contact}. We answer within 30 days.",
          "If you are not satisfied with our answer, you can complain to the authority that oversees personal data in Ethiopia.",
        ],
      },
      {
        heading: "Children",
        paragraphs: ["Suqe is for running a business. It is not meant for anyone under 18."],
      },
      {
        heading: "Changes",
        paragraphs: ["If we change this policy, we will say so in the app before the change takes effect."],
      },
    ],
  },
  am: {
    title: "የግል መረጃ ፖሊሲ",
    updated: UPDATED.am,
    sections: [
      {
        heading: "እኛ ማን ነን",
        paragraphs: [
          "{operator} ሱቄን (Suqe) ያስተዳድራል። ሱቄ ሱቅን ለማስተዳደር የሚረዳ መተግበሪያ ነው፤ ሽያጭ፣ ክምችት፣ ዱቤ፣ ፕሮፎርማ እና የኦንላይን ሱቅ።",
          "ይህ ፖሊሲ ስለ እርስዎ ምን እንደምንይዝ፣ ለምን እንደምንይዝ፣ እና ምን መጠየቅ እንደሚችሉ ይናገራል።",
          "ጥያቄ ካለዎት፦ {contact}።",
        ],
      },
      {
        heading: "የምንይዘው መረጃ",
        paragraphs: [
          "መለያዎ፦ ስምዎ፣ ስልክ ቁጥርዎ፣ ከሰጡ ኢሜይልዎ እና የይለፍ ቃልዎ። የይለፍ ቃሉን የምናስቀምጠው ተመልሶ በማይነበብ መልኩ ብቻ ነው።",
          "የሱቅዎ መዝገቦች፦ ዕቃዎች፣ ዋጋዎች፣ ክምችት፣ ሽያጮች፣ ግዢዎች፣ ወጪዎች፣ ደንበኞች፣ አቅራቢዎች፣ ዱቤ፣ ፕሮፎርማዎች፣ እና የሚጨምሩት ፋይል፤ ለምሳሌ አርማ እና የዕቃ ፎቶ።",
          "በኦንላይን ሱቅ ወይም በገበያው ከሚገዙ ሰዎች፦ የሚጽፉት ስም፣ ስልክ ቁጥር፣ የማድረሻ ቦታ እና መልዕክት።",
          "ሱቁ ስለ ዱቤያቸው የላከላቸውን ገጽ ከሚከፍቱ ደንበኞች፦ ለመጨረሻ ጊዜ የከፈቱበት ጊዜ፣ እና እዚያ የሚጽፉት የክፍያ ቁጥር እና የከፈሉት መጠን።",
          "መለያዎችን ለመጠበቅ፦ የገቡበት የኢንተርኔት አድራሻ (IP)፣ በኤስኤምኤስ የምንልካቸው ኮዶች (ተመልሰው በማይነበብ መልኩ)፣ እና የአስፈላጊ ተግባራት ታሪክ፤ ለምሳሌ የዋጋ ለውጥ ወይም የተሰረዘ ሽያጭ።",
          "ከታች ካለው የገባ ገንዘብ ማረጋገጫ በስተቀር ከስልክዎ ምንም አንወስድም፤ ያሉበትን ቦታም ሆነ የስልክዎን ዕውቂያዎች። ፎቶ የምናየው እርስዎ መርጠው ሲልኩ ብቻ ነው።",
        ],
      },
      {
        heading: "የገባ ገንዘብ ማረጋገጫ፤ እርስዎ ካበሩት ብቻ",
        paragraphs: [
          "የሱቅ ባለቤት የመረጧቸው ባንኮች ወደ ስልካቸው የሚልኩትን መልዕክት የባለቤቱ መተግበሪያ እንዲያነብ መፍቀድ ይችላሉ። ባለቤቱ እስኪያበሩት ድረስ ጠፍቶ ይቆያል፤ በአንድ ቁልፍም ይጠፋል።",
          "መተግበሪያው የሚከፍተው ከእነዚህ ባንኮች የመጣ መልዕክት ብቻ ነው። መልዕክቱ ገንዘብ መግባቱን ከተናገረ፣ የሚልክልን ይህን ነው፦ ምን ያህል እንደገባ፣ ባንኩን፣ የከፋዩን ስም እና የቁጥሩን የመጨረሻ አራት አሃዞች፣ የክፍያ ቁጥሩን እና ሰዓቱን።",
          "ቀሪ ሂሳብዎ፣ መልዕክቱ ራሱ እና የሌሎች ሰዎች መልዕክቶች ከስልክዎ አይወጡም። መተግበሪያው ማንበብ ያልቻለው የባንክ መልዕክት ካለ፣ ከፈለጉ ለድጋፋችን ማሳየት ይችላሉ። ስሞች እና ቁጥሮች አስቀድመው ይደበቃሉ።",
          "ሱቁ ይህን ገንዘብ ከሽያጮቹ ጎን ያያል። ገንዘቡ የሽያጭ ወይም የደንበኛ ዕዳ ክፍያ ከሆነ፣ የከፋዩ ስም ከክፍያው ጋር ይቆያል፤ ያው ሰው እንደገና ሲከፍል ሱቁ ያውቀዋል። ለምን እንደተከፈለ ካልታወቀ፣ ከ90 ቀን በኋላ ማን እንደከፈለ እንረሳለን። ባለቤቱ የሱቁ ገንዘብ አይደለም ካሉ ወዲያውኑ እንረሳለን።",
        ],
      },
      {
        heading: "የማታ መልዕክት፤ ቴሌግራም ካገናኙ ብቻ",
        paragraphs: [
          "ባለቤት ወይም ስራ አስኪያጅ የቀኑን ውሎ በየማታው በራሳቸው ቴሌግራም ማግኘት ይችላሉ። ራሳቸው እስኪያገናኙት ድረስ ወደ ቴሌግራም ምንም አይሄድም። በማንኛውም ጊዜ ማቆም ወይም ማቋረጥ ይችላሉ።",
          "በመልዕክቱ ውስጥ ያለው የሱቁ እና የቅርንጫፎቹ ስም፣ የቀኑ ሂሳብ እና የዕቃዎች ስም ነው። የደንበኛ ወይም የሰራተኛ ስም በፍጹም አይኖርበትም።",
          "የሚሄደው በቴሌግራም በኩል ነው፤ ቴሌግራም ከኢትዮጵያ ውጭ ያለ ድርጅት ነው። እዚያ እስኪሰርዙት ድረስ በቻትዎ ውስጥ ይቆያል። ቴሌግራም መልዕክቶችን እንዴት እንደሚይዝ የራሱ የግል መረጃ ፖሊሲ ይናገራል። ቴሌግራምዎን መክፈት የሚችል ሰው መልዕክቱን ማንበብ ይችላል።",
          "ከቴሌግራምዎ የምንይዘው የቻቱን ቁጥር፣ እዚያ የሚጠቀሙበትን ስም፣ እና መልዕክቱን በስንት ሰዓትና በየትኛው ቋንቋ እንደሚፈልጉ ነው። የቴሌግራም ስልክ ቁጥርዎን እና ዕውቂያዎችዎን አናይም። ለቦታችን የሚጽፉትንም አንይዝም።",
          "ሲያቋርጡ፣ ከሱቁ ሲወጡ ወይም መለያዎን ሲሰርዙ ይህን ሁሉ ወዲያውኑ እንሰርዛለን።",
        ],
      },
      {
        heading: "ለምን እንይዘዋለን",
        paragraphs: [
          "አገልግሎቱን ለመስጠት፦ እርስዎን ለማስገባት፣ መዝገቦችዎን ለመያዝ እና ለቡድንዎ ለማሳየት።",
          "ስልክ ቁጥሩ የእርስዎ መሆኑን የሚያረጋግጥ ኮድ በኤስኤምኤስ ለመላክ።",
          "ድጋፍ ሲጠይቁ ለመርዳት፣ እና የዕቅድዎን ክፍያ ለመጠየቅ።",
          "አገልግሎቱን ደህንነቱ የተጠበቀ ለማድረግ እና ሕጉን ለመከተል።",
          "መረጃዎን አንሸጥም። ማስታወቂያም አናሳይዎትም።",
        ],
      },
      {
        heading: "ማን ሊያየው ይችላል",
        paragraphs: [
          "ቡድንዎ ሥራው የሚፈቅደውን ያያል። ማን እንደሚቀላቀል እና እያንዳንዱ ምን እንደሚሰራ የሚወስነው ባለቤቱ ነው።",
          "የሱቄ ድጋፍ ሱቅን የሚያየው ለመርዳት ብቻ ነው። ማየት ይችላል እንጂ ምንም መቀየር አይችልም። እያንዳንዱ ጉብኝት በሱቁ ታሪክ ውስጥ ይጻፋል።",
          "ገዢዎች የሚያዩት ሱቁ በኦንላይን ሱቁ ያስቀመጠውን እና የተላከላቸውን ፕሮፎርማ ብቻ ነው።",
          "በዱቤ የሚገዛ ደንበኛ፣ ሱቁ ሊንኩን ከላከለት የራሱን ገጽ ያያል፦ የወሰደውን፣ የከፈለውን፣ የቀረውን እና የት እንደሚከፍል። ሊንኩ ያለው ሰው ሁሉ ገጹን መክፈት ይችላል። ሱቁ በማንኛውም ጊዜ ሊዘጋው ይችላል።",
          "አገልግሎቱን እንድንሰጥ የሚረዱን ድርጅቶች፦ የምንከራያቸው ኮምፒውተሮች (ሰርቨሮች)፣ እና ኮዶችን የሚያደርሰው የኤስኤምኤስ ድርጅት፤ ስልክ ቁጥሩን እና መልዕክቱን ይቀበላል። ኢሜይል ስንልክ በኢሜይል ድርጅት በኩል ይሄዳል። ቴሌግራም ካገናኙ፣ የማታ መልዕክቱን የሚያደርሰው ቴሌግራም ነው።",
          "የመንግሥት አካላት፤ የኢትዮጵያ ሕግ ሲያዝ ብቻ።",
        ],
      },
      {
        heading: "የሱቅዎ ደንበኞች",
        paragraphs: [
          "አንድ ሱቅ ስለ ደንበኞቹ እና አቅራቢዎቹ የያዘው መዝገብ የሱቁ ነው። ምን እንደሚይዝ የሚወስነው ሱቁ ነው፤ ለመያዝም መብት ሊኖረው ይገባል።",
          "እነዚህን መዝገቦች የምንይዘው ለሱቁ ነው። የምንጠቀምባቸውም አገልግሎቱን ለሱቁ ለመስጠት ብቻ ነው።",
          "ሱቅ ለደንበኞቹ የሚጽፈው ከራሱ ስልክ ነው። መተግበሪያው ቃላቱን ያዘጋጃል። እኛ ራሳችን ለሱቅ ደንበኞች ምንም አንልክም።",
          "የአንድ ሱቅ ደንበኛ ነዎት? ሱቁ ስለ እርስዎ የያዘውን ለማየት፣ ለማስተካከል ወይም ለማሰረዝ መጀመሪያ ሱቁን ይጠይቁ። ካልሆነ እኛን ያግኙን፦ {contact}።",
        ],
      },
      {
        heading: "ለምን ያህል ጊዜ እንይዘዋለን",
        paragraphs: [
          "መለያዎ ክፍት እስከሆነ ድረስ።",
          "በሱቅ ውስጥ የሚሰራ ሰው መለያውን ሲሰርዝ ወዲያውኑ ይሰረዛል። ስሙ ግን ባደረጋቸው ሽያጮች እና መዝገቦች ላይ ይቀራል፤ እነዚህ የሱቁ መዝገቦች ናቸው።",
          "የሱቅ ብቸኛ ባለቤት መለያውን ሲሰርዝ፣ ሱቁ እና ውስጡ ያለው ሁሉ ከ{days} ቀን በኋላ ይጠፋል። እስከዚያ ድረስ ባለቤቱ ሐሳቡን መቀየር ይችላል።",
          "ለአደጋ ጊዜ የምናስቀምጣቸው ቅጂዎች በ{backup_days} ቀን ውስጥ ይተካሉ።",
          "ሱቁ መጥፋቱን የሚያሳይ አጭር መዝገብ፣ እና ሱቁ ለኛ የከፈለበትን የክፍያ ሰነድ እንይዛለን፤ ሕጉ የራሳችንን ሂሳብ እንድንይዝ ያዛል።",
        ],
      },
      {
        heading: "እንዴት እንጠብቀዋለን",
        paragraphs: [
          "ከሱቄ ጋር ያለው ግንኙነት የተመሰጠረ ነው (HTTPS)።",
          "የይለፍ ቃሎች እና የኤስኤምኤስ ኮዶች ተመልሰው በማይነበብ መልኩ ይቀመጣሉ።",
          "የእያንዳንዱ ሱቅ መዝገብ ከሌሎች ሱቆች ተለይቶ ይቀመጣል።",
          "ምንም ሥርዓት ፍጹም አስተማማኝ አይደለም። መረጃዎን አደጋ ላይ የሚጥል ነገር ቢፈጠር እናሳውቅዎታለን።",
        ],
      },
      {
        heading: "ምን መጠየቅ ይችላሉ",
        paragraphs: [
          "በኢትዮጵያ የግል መረጃ ጥበቃ አዋጅ (ቁጥር 1321/2016) መሰረት፣ ስለ እርስዎ የያዝነውን ለማየት፣ እንዲስተካከል ወይም እንዲሰረዝ መጠየቅ ይችላሉ።",
          "አብዛኛውን በመተግበሪያው ውስጥ ራስዎ መቀየር ይችላሉ። መለያዎንም በ«ተጨማሪ» ውስጥ መሰረዝ ይችላሉ።",
          "ለሌላ ማንኛውም ጥያቄ ያግኙን፦ {contact}። በ30 ቀን ውስጥ እንመልሳለን።",
          "በመልሳችን ካልረኩ፣ በኢትዮጵያ የግል መረጃን ለሚቆጣጠረው የመንግሥት አካል ቅሬታ ማቅረብ ይችላሉ።",
        ],
      },
      {
        heading: "ልጆች",
        paragraphs: ["ሱቄ ንግድ ለማስተዳደር ነው። ከ18 ዓመት በታች ለሆኑ የተሰራ አይደለም።"],
      },
      {
        heading: "ለውጦች",
        paragraphs: ["ይህን ፖሊሲ ከቀየርን፣ ለውጡ ከመጀመሩ በፊት በመተግበሪያው ውስጥ እናሳውቃለን።"],
      },
    ],
  },
};

// --------------------------------------------------------------------------- //
// Terms of use
// --------------------------------------------------------------------------- //

const TERMS: Record<Language, LegalDocument> = {
  en: {
    title: "Terms of use",
    updated: UPDATED.en,
    sections: [
      {
        heading: "About these terms",
        paragraphs: [
          "These terms are an agreement between you and {operator}, which runs Suqe. By creating an account or using Suqe, you agree to them.",
        ],
      },
      {
        heading: "Your account",
        paragraphs: [
          "Give your real name and a phone number that is yours.",
          "Keep your password to yourself. You are responsible for what is done with your account.",
          "A shop's owner is responsible for the people they add to the team, and for what they allow each one to do.",
        ],
      },
      {
        heading: "Your records",
        paragraphs: [
          "The records you put in Suqe are yours. We keep and use them only to give you the service.",
          "You must have the right to keep your customers' and suppliers' details in Suqe, and must use them lawfully.",
          "On the web, you can download your sales, stock and credit as spreadsheet files (CSV) at any time, from Reports and Credit.",
        ],
      },
      {
        heading: "Free trial and paying",
        paragraphs: [
          "A new shop is free for the trial period shown when it signs up.",
          "After that, a plan is paid as shown in the app, for one, three, six or twelve months.",
          "If a plan is not paid, the shop can still see its records, but cannot add new ones until it pays. Nothing is deleted because a payment is late.",
          "Prices may change. A change never affects a period you have already paid for, and we tell you before it applies.",
        ],
      },
      {
        heading: "Receipts and taxes",
        paragraphs: [
          "Receipts and proformas from Suqe are records for you and your customer. They are not tax receipts or invoices approved by the tax authority.",
          "You are responsible for your own taxes, and for any cash register or receipt the tax authority requires of your business.",
        ],
      },
      {
        heading: "The payment check",
        paragraphs: [
          "The payment check shows what your bank's messages say. A message can come late, not come at all, or be a false one that only looks like the bank's.",
          "It helps you to notice. It does not take the place of your bank. For a large amount, look in your account before you hand over the goods.",
          "It can also take a payment off what a customer owes, by itself. It may be wrong about who paid. You are told each time, and can undo it.",
        ],
      },
      {
        heading: "The evening message",
        paragraphs: [
          "The evening message is put together from what your shop wrote down that day. What nobody wrote down, it cannot know. “All is good” means that what was checked agrees, and not that nothing is missing.",
          "It may come late, or not at all, when Telegram or the internet is down. The same answer is in the app.",
          "It helps you to know where to look. It does not say who is at fault. Ask first.",
        ],
      },
      {
        heading: "Writing to customers who owe you",
        paragraphs: [
          "Suqe prepares the message, and you send it. What you send, to whom and how often is your responsibility.",
          "Write politely, and only to the person who owes you. Do not threaten or shame anybody, and do not show their page to others.",
        ],
      },
      {
        heading: "Fair use",
        paragraphs: [
          "Do not use Suqe to sell anything the law forbids, to cheat buyers, or to send unwanted messages.",
          "Do not try to break into Suqe, slow it down, or reach another shop's records.",
          "We may suspend an account that breaks these rules. Where we can, we warn you first.",
        ],
      },
      {
        heading: "The service",
        paragraphs: [
          "We work to keep Suqe running and your records safe, with regular backups.",
          "It may sometimes stop for repairs, or for reasons beyond our control. The phone app keeps sales made without internet and sends them when the internet returns.",
          "We may change or improve the service. If we ever stop it altogether, we will tell you at least 30 days ahead, so you can take your records.",
        ],
      },
      {
        heading: "Responsibility",
        paragraphs: [
          "Suqe is provided as it is. As far as the law allows, we are not responsible for lost profit, or for losses that come indirectly from using it.",
          "As far as the law allows, our total responsibility is limited to what you paid us in the last three months.",
          "Nothing in these terms takes away rights the law gives you.",
        ],
      },
      {
        heading: "Ending",
        paragraphs: [
          "You can stop at any time, and delete your account under More.",
          "When a shop's only owner deletes their account, the shop is erased {days} days later, as the privacy policy explains.",
        ],
      },
      {
        heading: "Changes and law",
        paragraphs: [
          "We may change these terms. We will tell you in the app before a change takes effect.",
          "These terms follow the laws of Ethiopia.",
          "Questions: {contact}.",
        ],
      },
    ],
  },
  am: {
    title: "የአጠቃቀም ደንቦች",
    updated: UPDATED.am,
    sections: [
      {
        heading: "ስለ እነዚህ ደንቦች",
        paragraphs: [
          "እነዚህ ደንቦች በእርስዎ እና ሱቄን በሚያስተዳድረው {operator} መካከል ያለ ስምምነት ናቸው። መለያ ሲከፍቱ ወይም ሱቄን ሲጠቀሙ በእነዚህ ደንቦች ይስማማሉ።",
        ],
      },
      {
        heading: "መለያዎ",
        paragraphs: [
          "እውነተኛ ስምዎን እና የራስዎን ስልክ ቁጥር ይስጡ።",
          "የይለፍ ቃልዎን ለማንም አይስጡ። በመለያዎ ለሚሰራው ነገር ኃላፊነቱ የእርስዎ ነው።",
          "የሱቅ ባለቤት ወደ ቡድኑ ለሚያስገባቸው ሰዎች፣ እና እያንዳንዳቸው እንዲሰሩ ለሚፈቅድላቸው ነገር ኃላፊ ነው።",
        ],
      },
      {
        heading: "መዝገቦችዎ",
        paragraphs: [
          "በሱቄ ውስጥ የሚያስገቡት መዝገብ የእርስዎ ነው። የምንይዘው እና የምንጠቀምበት አገልግሎቱን ለእርስዎ ለመስጠት ብቻ ነው።",
          "የደንበኞችዎን እና የአቅራቢዎችዎን መረጃ በሱቄ ለመያዝ መብት ሊኖርዎት ይገባል፤ በሕጉ መሰረትም ሊጠቀሙበት ይገባል።",
          "በድረ-ገጹ ላይ ሽያጭዎን፣ ክምችትዎን እና ዱቤዎን በማንኛውም ጊዜ እንደ ሰንጠረዥ ፋይል (CSV) ማውረድ ይችላሉ፤ ከ«ሪፖርቶች» እና ከ«ዱቤ»።",
        ],
      },
      {
        heading: "ነጻ ጊዜ እና ክፍያ",
        paragraphs: [
          "አዲስ ሱቅ ሲመዘገብ ለሚታየው ጊዜ ነጻ ነው።",
          "ከዚያ በኋላ ዕቅዱ በመተግበሪያው እንደሚታየው ይከፈላል፤ ለ1፣ ለ3፣ ለ6 ወይም ለ12 ወር።",
          "ክፍያ ካልተፈጸመ ሱቁ መዝገቦቹን ማየት ይችላል፤ አዲስ መመዝገብ ግን የሚችለው ሲከፍል ነው። ክፍያ በመዘግየቱ ምንም ነገር አይሰረዝም።",
          "ዋጋዎች ሊቀየሩ ይችላሉ። ለውጡ አስቀድመው የከፈሉበትን ጊዜ አይነካም፤ ከመጀመሩም በፊት እናሳውቅዎታለን።",
        ],
      },
      {
        heading: "ደረሰኞች እና ግብር",
        paragraphs: [
          "የሱቄ ደረሰኞች እና ፕሮፎርማዎች ለእርስዎ እና ለደንበኛዎ መዝገብ ናቸው። በግብር ባለሥልጣኑ የጸደቁ የግብር ደረሰኞች ወይም የግብር ኢንቮይሶች አይደሉም።",
          "የራስዎ ግብር፣ እና የግብር ባለሥልጣኑ ለንግድዎ የሚጠይቀው የደረሰኝ ማሽን ወይም ደረሰኝ ኃላፊነቱ የእርስዎ ነው።",
        ],
      },
      {
        heading: "የገባ ገንዘብ ማረጋገጫ",
        paragraphs: [
          "የገባ ገንዘብ ማረጋገጫ የሚያሳየው የባንክዎ መልዕክት የሚናገረውን ነው። መልዕክት ሊዘገይ፣ ላይመጣ ወይም የባንኩን መስሎ የተላከ ሐሰተኛ ሊሆን ይችላል።",
          "ነገሩን እንዲያስተውሉ ይረዳዎታል እንጂ ባንክዎን አይተካም። ገንዘቡ ብዙ ከሆነ፣ ዕቃውን ከመስጠትዎ በፊት ሂሳብዎን ይመልከቱ።",
          "ክፍያን በራሱ ከደንበኛ ዕዳ ላይ መቀነስም ይችላል። ማን እንደከፈለ ሊሳሳት ይችላል። በእያንዳንዱ ጊዜ ይነግርዎታል፤ መቀልበስም ይችላሉ።",
        ],
      },
      {
        heading: "የማታ መልዕክት",
        paragraphs: [
          "የማታ መልዕክት የሚዘጋጀው ሱቅዎ በዕለቱ ከመዘገበው ነው። ያልተመዘገበ ነገር ካለ ሊያውቀው አይችልም። “ሁሉም ልክ ነው” ማለት የታየው ሁሉ ይስማማል ማለት ነው፤ ምንም አልጎደለም ማለት አይደለም።",
          "ቴሌግራም ወይም ኢንተርኔት ሲቋረጥ ሊዘገይ ወይም ላይመጣ ይችላል። ያው መልስ በመተግበሪያው ውስጥ አለ።",
          "የት እንደሚመለከቱ ይነግርዎታል እንጂ ጥፋቱ የማን እንደሆነ አይናገርም። አስቀድመው ይጠይቁ።",
        ],
      },
      {
        heading: "ዕዳ ላለባቸው ደንበኞች መጻፍ",
        paragraphs: [
          "ሱቄ መልዕክቱን ያዘጋጃል፤ የሚልኩት እርስዎ ነዎት። ምን፣ ለማን እና ምን ያህል ጊዜ እንደሚልኩ ኃላፊነቱ የእርስዎ ነው።",
          "በትህትና ይጻፉ፤ ዕዳ ላለበት ሰው ብቻ ይላኩ። ማንንም አያስፈራሩ ወይም አያሳፍሩ። ገጻቸውንም ለሌሎች አያሳዩ።",
        ],
      },
      {
        heading: "ተገቢ አጠቃቀም",
        paragraphs: [
          "ሱቄን ሕግ የከለከለውን ለመሸጥ፣ ገዢዎችን ለማታለል ወይም ያልተፈለገ መልዕክት ለመላክ አይጠቀሙበት።",
          "ወደ ሱቄ ሰብረው ለመግባት፣ ለማዘግየት ወይም የሌላ ሱቅን መዝገብ ለማየት አይሞክሩ።",
          "እነዚህን ደንቦች የሚጥስ መለያ ልናግድ እንችላለን። በሚቻልበት ጊዜ አስቀድመን እናስጠነቅቃለን።",
        ],
      },
      {
        heading: "አገልግሎቱ",
        paragraphs: [
          "ሱቄ እንዲሰራ እና መዝገቦችዎ እንዲጠበቁ እንሰራለን፤ በየጊዜው ቅጂ እናስቀምጣለን።",
          "አንዳንድ ጊዜ ለጥገና ወይም ከአቅማችን በላይ በሆነ ምክንያት ሊቆም ይችላል። የስልኩ መተግበሪያ ያለ ኢንተርኔት የተደረጉ ሽያጮችን ይይዛል፤ ኢንተርኔት ሲመለስም ይልካቸዋል።",
          "አገልግሎቱን ልንቀይር ወይም ልናሻሽል እንችላለን። ሙሉ በሙሉ ካቆምነው፣ መዝገቦችዎን እንዲወስዱ ቢያንስ ከ30 ቀን በፊት እናሳውቅዎታለን።",
        ],
      },
      {
        heading: "ኃላፊነት",
        paragraphs: [
          "ሱቄ የሚሰጠው እንዳለ ነው። ሕጉ በሚፈቅደው መጠን፣ ለጠፋ ትርፍ ወይም በተዘዋዋሪ ለሚመጣ ጉዳት ኃላፊ አንሆንም።",
          "ሕጉ በሚፈቅደው መጠን፣ ጠቅላላ ኃላፊነታችን ባለፉት ሦስት ወራት ከከፈሉን ገንዘብ አይበልጥም።",
          "በእነዚህ ደንቦች ውስጥ ያለ ምንም ነገር ሕጉ የሰጠዎትን መብት አይወስድም።",
        ],
      },
      {
        heading: "ማቆም",
        paragraphs: [
          "በማንኛውም ጊዜ ማቆም ይችላሉ፤ መለያዎንም በ«ተጨማሪ» ውስጥ መሰረዝ ይችላሉ።",
          "የሱቅ ብቸኛ ባለቤት መለያውን ሲሰርዝ፣ የግል መረጃ ፖሊሲው እንደሚያስረዳው ሱቁ ከ{days} ቀን በኋላ ይጠፋል።",
        ],
      },
      {
        heading: "ለውጦች እና ሕግ",
        paragraphs: [
          "እነዚህን ደንቦች ልንቀይር እንችላለን። ለውጡ ከመጀመሩ በፊት በመተግበሪያው ውስጥ እናሳውቃለን።",
          "እነዚህ ደንቦች የኢትዮጵያን ሕግ ይከተላሉ።",
          "ጥያቄ ካለዎት፦ {contact}።",
        ],
      },
    ],
  },
};

// --------------------------------------------------------------------------- //
// Deleting an account: the page Google Play links to
// --------------------------------------------------------------------------- //

const DELETION: Record<Language, LegalDocument> = {
  en: {
    title: "Delete your Suqe account",
    updated: UPDATED.en,
    sections: [
      {
        heading: "How to delete it",
        paragraphs: [
          "You can delete your account in the phone app, or here on the web.",
          "In the phone app: open More, then tap Delete your account.",
          "On the web: sign in, open More, then choose Delete your account.",
        ],
      },
      {
        heading: "What happens",
        paragraphs: [
          "If you work in a shop: your account is deleted at once. You leave every shop and can no longer sign in. Your name stays on the sales you made, because they are the shop's records.",
          "If you are a shop's only owner: the shop and all its records are erased {days} days after you ask. Its online shop closes at once. Until that day, you can sign in and keep the shop.",
          "We keep a short record that the shop was erased, with the invoices for what it paid, as the law requires.",
        ],
      },
    ],
  },
  am: {
    title: "የሱቄ መለያዎን ይሰርዙ",
    updated: UPDATED.am,
    sections: [
      {
        heading: "እንዴት እንደሚሰረዝ",
        paragraphs: [
          "መለያዎን በስልኩ መተግበሪያ ወይም እዚህ በድረ-ገጹ መሰረዝ ይችላሉ።",
          "በስልኩ መተግበሪያ፦ «ተጨማሪ»ን ይክፈቱ፣ ከዚያ «መለያዎን ይሰርዙ»ን ይንኩ።",
          "በድረ-ገጹ፦ ይግቡ፣ «ተጨማሪ»ን ይክፈቱ፣ ከዚያ «መለያዎን ይሰርዙ»ን ይምረጡ።",
        ],
      },
      {
        heading: "ምን ይሆናል",
        paragraphs: [
          "በሱቅ ውስጥ የሚሰሩ ከሆነ፦ መለያዎ ወዲያውኑ ይሰረዛል። ከሁሉም ሱቆች ይወጣሉ፤ ዳግም መግባት አይችሉም። ስምዎ ግን ባደረጓቸው ሽያጮች ላይ ይቀራል፤ እነሱ የሱቁ መዝገቦች ናቸው።",
          "የሱቅ ብቸኛ ባለቤት ከሆኑ፦ ሱቁ እና መዝገቦቹ ሁሉ ከጠየቁ ከ{days} ቀን በኋላ ይጠፋሉ። የኦንላይን ሱቁ ወዲያውኑ ይዘጋል። እስከዚያ ቀን ድረስ ገብተው ሱቁን ማስቀረት ይችላሉ።",
          "ሱቁ መጥፋቱን የሚያሳይ አጭር መዝገብ፣ እና የከፈለበትን የክፍያ ሰነድ ሕጉ እንደሚያዝ እንይዛለን።",
        ],
      },
    ],
  },
};

export function privacyPolicy(language: Language, about: About | null): LegalDocument {
  return filled(PRIVACY[language], about, language);
}

export function termsOfUse(language: Language, about: About | null): LegalDocument {
  return filled(TERMS[language], about, language);
}

export function deletionHelp(language: Language, about: About | null): LegalDocument {
  return filled(DELETION[language], about, language);
}
