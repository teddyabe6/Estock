import type { Metadata } from "next";
import { notFound } from "next/navigation";

import { GuideTopic } from "@/components/Guide";
import { topicAt } from "@/lib/guide";
import { aboutPage, siteAddress } from "@/lib/guide/page";

type Props = { params: Promise<{ topic: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const topic = topicAt((await params).topic);
  return topic ? aboutPage(topic.title, topic.lead) : {};
}

/** One topic of the guide: /guide/sell. The phone app opens some of these itself. */
export default async function GuideTopicPage({ params }: Props) {
  const { topic } = await params;
  if (!topicAt(topic)) notFound();
  return <GuideTopic slug={topic} site={await siteAddress()} />;
}
