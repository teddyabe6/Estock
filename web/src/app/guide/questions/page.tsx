import { GuideQuestions } from "@/components/Guide";
import { aboutPage, siteAddress } from "@/lib/guide/page";

export const generateMetadata = () =>
  aboutPage(
    { en: "Questions and problems", am: "ጥያቄዎችና ችግሮች" },
    { en: "What people ask about Suqe, and what to do when something goes wrong.", am: "ስለ ሱቄ የሚጠየቁ ጥያቄዎችና ችግር ሲገጥም የሚደረግ።" },
  );

export default async function GuideQuestionsPage() {
  return <GuideQuestions site={await siteAddress()} />;
}
