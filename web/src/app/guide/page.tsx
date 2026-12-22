import { GuideHome } from "@/components/Guide";
import { aboutPage, GUIDE_LEAD, GUIDE_TITLE } from "@/lib/guide/page";

export const generateMetadata = () => aboutPage(GUIDE_TITLE, GUIDE_LEAD);

/** How to use Suqe: a search box, the first day's four jobs, and every topic. */
export default function GuidePage() {
  return <GuideHome />;
}
