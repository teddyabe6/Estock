import { GuideAll } from "@/components/Guide";
import { aboutPage, GUIDE_LEAD, GUIDE_TITLE, siteAddress } from "@/lib/guide/page";

export const generateMetadata = () => aboutPage(GUIDE_TITLE, GUIDE_LEAD);

/** The whole guide on one page, to print or to save as a PDF and pass on. */
export default async function GuideAllPage() {
  return <GuideAll site={await siteAddress()} />;
}
