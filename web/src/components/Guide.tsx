"use client";

/**
 * The guide's pages: how to use Suqe, step by step, for anybody in a shop.
 *
 * Read mostly on a phone, opened from the app, by somebody stuck on one
 * thing: so a topic is short, the picture is under the step it shows, and
 * the first page is a search box and a list. A wide screen adds the whole
 * list down the side. The words are in src/lib/guide.
 */

import Link from "next/link";
import { useEffect, useState, type ReactNode } from "react";

import { BrandLockup } from "@/components/Brand";
import { LanguageSwitch } from "@/components/LanguageSwitch";
import { NavIcon, type NavIconName } from "@/components/NavIcons";
import { SupportContact } from "@/components/SupportContact";
import {
  groups,
  plain,
  questions,
  QUESTIONS,
  ROLE_JOBS,
  ROLE_NAMES,
  search,
  shot,
  topicAt,
  WHO,
  type Line,
  type Part,
  type Question,
  type Role,
  type Text,
  type Topic,
} from "@/lib/guide";
import { tr, useLanguage } from "@/lib/i18n";

/** The four jobs of a first day, for somebody who has just arrived. */
const FIRST_DAY = ["open-a-shop", "add-goods", "sell", "end-of-day"];

/** What every page needs to know besides its words. */
type Place = {
  /** This site's address, as somebody types it. */
  site: string;
  /** All of it on one page: a link goes down the page, and still works in a PDF. */
  onePage?: boolean;
};

function addressOf(slug: string, onePage?: boolean): string {
  return onePage ? `#${slug}` : `/guide/${slug}`;
}

// ---------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------

/** Text with its marks drawn: a button's name, a link to a topic, this site's address. */
function Words({ text, site, onePage }: Place & { text: Text }) {
  const { language } = useLanguage();
  return (
    <>
      {text[language]
        .split(/(\[\[.+?\]\]|\(\(.+?\|.+?\)\)|\{site\})/)
        .filter((piece) => piece !== "")
        .map((piece, index) => {
          const button = /^\[\[(.+)\]\]$/.exec(piece)?.[1];
          if (button) {
            return (
              <b key={index} className="guide-key">
                {button}
              </b>
            );
          }
          const link = /^\(\((.+?)\|(.+)\)\)$/.exec(piece);
          if (link) {
            return (
              <Link key={index} href={addressOf(link[1], onePage)}>
                {link[2]}
              </Link>
            );
          }
          if (piece === "{site}") {
            return (
              <b key={index} className="guide-key">
                {site}
              </b>
            );
          }
          return piece;
        })}
    </>
  );
}

function Shot({ name }: { name: string }) {
  const { language } = useLanguage();
  const picture = shot(name, language);
  if (!picture) return null;
  return (
    <figure className="guide-shot">
      {/* The step beside it already says what it shows, so a screen reader is
          not told it twice. Its size is given, so nothing jumps as it loads. */}
      {/* eslint-disable-next-line @next/next/no-img-element -- already small, and already the right size */}
      <img src={picture.src} width={picture.width} height={picture.height} alt="" loading="lazy" decoding="async" />
    </figure>
  );
}

function Note({ kind, children }: { kind: "tip" | "careful" | "computer"; children: ReactNode }) {
  return (
    <div className={`guide-note ${kind}`}>
      <NavIcon name={kind} />
      <div>{children}</div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// A topic
// ---------------------------------------------------------------------------

function Lines({ lines, numbered, ...place }: Place & { lines: Line[]; numbered: boolean }) {
  const items = lines.map((line) => (
    <li key={line.en} className={line.shot ? "with-shot" : undefined}>
      <p>
        <Words text={line} {...place} />
      </p>
      {line.shot && <Shot name={line.shot} />}
    </li>
  ));
  return numbered ? <ol className="guide-steps">{items}</ol> : <ul className="guide-points">{items}</ul>;
}

/** Who may do what: a tick for each role the server allows. */
function Roles() {
  const { language } = useLanguage();
  const roles = Object.keys(ROLE_NAMES) as Role[];
  return (
    <div className="guide-roles" data-keep-grid>
      <table>
        <thead>
          <tr>
            <td />
            {roles.map((role) => (
              <th key={role} scope="col">
                {ROLE_NAMES[role][language]}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {ROLE_JOBS.map((job) => (
            <tr key={job.en}>
              <th scope="row">{job[language]}</th>
              {roles.map((role) => (
                <td key={role} aria-label={job.roles.includes(role) ? tr("Yes") : tr("No")}>
                  {job.roles.includes(role) ? <span className="yes">✓</span> : <span className="no">–</span>}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function PartOf({ part, id, ...place }: Place & { part: Part; id: string }) {
  const { language } = useLanguage();
  return (
    <section id={id} className="guide-part">
      {part.title && <h2>{part.title[language]}</h2>}
      {part.intro && (
        <p className="guide-intro">
          <Words text={part.intro} {...place} />
        </p>
      )}
      {part.steps && <Lines lines={part.steps} numbered {...place} />}
      {part.points && <Lines lines={part.points} numbered={false} {...place} />}
      {part.roles && <Roles />}
      {part.tip && (
        <Note kind="tip">
          <p>
            <Words text={part.tip} {...place} />
          </p>
        </Note>
      )}
      {part.careful && (
        <Note kind="careful">
          <p>
            <Words text={part.careful} {...place} />
          </p>
        </Note>
      )}
    </section>
  );
}

function TopicBody({ topic, here, ...place }: Place & { topic: Topic; /** The parts to jump to. */ here?: ReactNode }) {
  const { language } = useLanguage();
  return (
    <>
      <p className="guide-lead">{topic.lead[language]}</p>
      <p className="guide-who">
        <NavIcon name="customers" />
        {WHO[topic.who][language]}
      </p>
      {here}
      {topic.parts.map((part, index) => (
        <PartOf key={part.title?.en ?? index} part={part} id={`${topic.slug}-${index + 1}`} {...place} />
      ))}
      {topic.computer && (
        <Note kind="computer">
          <h3>{tr("On a computer")}</h3>
          {topic.computer.map((text) => (
            <p key={text.en}>
              <Words text={text} {...place} />
            </p>
          ))}
        </Note>
      )}
    </>
  );
}

function QuestionBody({ question, ...place }: Place & { question: Question }) {
  const { language } = useLanguage();
  const topic = question.topic ? topicAt(question.topic) : undefined;
  return (
    <>
      {question.answer.map((text) => (
        <p key={text.en}>
          <Words text={text} {...place} />
        </p>
      ))}
      {topic && (
        <p>
          <Link href={addressOf(topic.slug, place.onePage)} className="guide-more">
            {tr("Read more: {topic}", { topic: topic.title[language] })}
          </Link>
        </p>
      )}
    </>
  );
}

// ---------------------------------------------------------------------------
// The frame round every page
// ---------------------------------------------------------------------------

function Side({ current }: { current?: string }) {
  const { language } = useLanguage();
  const link = (slug: string, title: string) => (
    <li key={slug}>
      <Link href={`/guide/${slug}`} aria-current={slug === current ? "page" : undefined}>
        {title}
      </Link>
    </li>
  );
  return (
    <nav className="guide-side" aria-label={tr("All topics")}>
      {groups.map((group) => (
        <div key={group.title.en}>
          <h2>{group.title[language]}</h2>
          <ul>{group.topics.map((topic) => link(topic.slug, topic.title[language]))}</ul>
        </div>
      ))}
      <div>
        <ul>{link(QUESTIONS, tr("Questions and problems"))}</ul>
      </div>
    </nav>
  );
}

function Frame({ current, side = true, children }: { current?: string; side?: boolean; children: ReactNode }) {
  return (
    <div className="guide">
      <header className="guide-head">
        <Link href="/" className="guide-brand" aria-label={tr("ሱቄ (Suqe) — Home")}>
          <BrandLockup size={34} />
        </Link>
        <LanguageSwitch />
      </header>
      <div className={side ? "guide-frame has-side" : "guide-frame"}>
        {side && <Side current={current} />}
        <main>{children}</main>
      </div>
      <footer className="guide-foot">
        <SupportContact />
        <p className="sub no-print">
          <Link href="/guide">{tr("All topics")}</Link>
          {" · "}
          <Link href="/guide/all">{tr("The whole guide on one page, to print")}</Link>
          {" · "}
          <Link href="/privacy">{tr("Privacy policy")}</Link>
          {" · "}
          <Link href="/terms">{tr("Terms of use")}</Link>
        </p>
      </footer>
    </div>
  );
}

function Back() {
  return (
    <Link href="/guide" className="guide-back">
      <NavIcon name="back" />
      {tr("All topics")}
    </Link>
  );
}

function Card({ href, icon, title, lead }: { href: string; icon: NavIconName; title: string; lead: string }) {
  return (
    <Link href={href} className="guide-card">
      <span className="guide-icon">
        <NavIcon name={icon} />
      </span>
      <span>
        <strong>{title}</strong>
        <span className="sub">{lead}</span>
      </span>
    </Link>
  );
}

// ---------------------------------------------------------------------------
// The pages
// ---------------------------------------------------------------------------

export function GuideHome() {
  const { language } = useLanguage();
  const [typed, setTyped] = useState("");
  const looking = typed.trim() !== "";
  const found = looking ? search(typed) : null;

  return (
    <Frame side={false}>
      <div className="guide-hero">
        <h1>{tr("How to use Suqe")}</h1>
        <p>{tr("Short steps with pictures, for everyone who works in the shop.")}</p>
        <form role="search" onSubmit={(event) => event.preventDefault()}>
          <NavIcon name="search" />
          <input
            type="search"
            value={typed}
            onChange={(event) => setTyped(event.target.value)}
            placeholder={tr("What do you want to do?")}
            aria-label={tr("Search the guide")}
            enterKeyHint="search"
          />
        </form>
      </div>

      {found ? (
        <section aria-live="polite" className="guide-found">
          {found.topics.length + found.questions.length === 0 && (
            <p className="guide-none">{tr("Nothing found. Try another word.")}</p>
          )}
          {found.topics.length > 0 && (
            <div className="guide-cards">
              {found.topics.map((topic) => (
                <Card
                  key={topic.slug}
                  href={`/guide/${topic.slug}`}
                  icon={topic.icon}
                  title={topic.title[language]}
                  lead={topic.lead[language]}
                />
              ))}
            </div>
          )}
          {found.questions.length > 0 && (
            <>
              <h2>{tr("Questions and problems")}</h2>
              <QuestionLinks list={found.questions} />
            </>
          )}
        </section>
      ) : (
        <>
          <section>
            <h2>{tr("Your first day")}</h2>
            <ol className="guide-path">
              {FIRST_DAY.map((slug) => topicAt(slug)).map(
                (topic) =>
                  topic && (
                    <li key={topic.slug}>
                      <Link href={`/guide/${topic.slug}`}>{topic.title[language]}</Link>
                    </li>
                  ),
              )}
            </ol>
          </section>
          {groups.map((group) => (
            <section key={group.title.en}>
              <h2>{group.title[language]}</h2>
              <div className="guide-cards">
                {group.topics.map((topic) => (
                  <Card
                    key={topic.slug}
                    href={`/guide/${topic.slug}`}
                    icon={topic.icon}
                    title={topic.title[language]}
                    lead={topic.lead[language]}
                  />
                ))}
              </div>
            </section>
          ))}
          <section>
            <h2>{tr("Questions and problems")}</h2>
            <QuestionLinks list={questions} />
          </section>
        </>
      )}
    </Frame>
  );
}

/** Where on the page of questions one is. */
function anchorOf(question: Question): string {
  return `q${questions.indexOf(question) + 1}`;
}

function QuestionLinks({ list }: { list: Question[] }) {
  const { language } = useLanguage();
  return (
    <ul className="guide-asked">
      {list.map((question) => (
        <li key={question.ask.en}>
          <Link href={`/guide/${QUESTIONS}#${anchorOf(question)}`}>{plain(question.ask[language])}</Link>
        </li>
      ))}
    </ul>
  );
}

export function GuideTopic({ slug, site }: Place & { slug: string }) {
  const { language } = useLanguage();
  const topic = topicAt(slug);
  if (!topic) return null;
  const titled = topic.parts.filter((part) => part.title);
  const next = topic.next.map((other) => topicAt(other)).filter((other): other is Topic => Boolean(other));

  return (
    <Frame current={slug}>
      <article>
        <Back />
        <h1>{topic.title[language]}</h1>
        <TopicBody
          topic={topic}
          site={site}
          here={
            titled.length > 2 && (
              <nav className="guide-here" aria-label={tr("On this page")}>
                {topic.parts.map(
                  (part, index) =>
                    part.title && (
                      <a key={part.title.en} href={`#${topic.slug}-${index + 1}`}>
                        {part.title[language]}
                      </a>
                    ),
                )}
              </nav>
            )
          }
        />
      </article>
      <section className="guide-next">
        <h2>{tr("Read next")}</h2>
        <div className="guide-cards">
          {next.map((other) => (
            <Card
              key={other.slug}
              href={`/guide/${other.slug}`}
              icon={other.icon}
              title={other.title[language]}
              lead={other.lead[language]}
            />
          ))}
        </div>
      </section>
    </Frame>
  );
}

export function GuideQuestions({ site }: Place) {
  const { language } = useLanguage();
  /** The one a link led to, opened: the rest wait to be asked. */
  const [open, setOpen] = useState<string | null>(null);
  useEffect(() => {
    const read = () => setOpen(window.location.hash.slice(1) || null);
    read();
    window.addEventListener("hashchange", read);
    return () => window.removeEventListener("hashchange", read);
  }, []);
  useEffect(() => {
    if (open) document.getElementById(open)?.scrollIntoView({ block: "start" });
  }, [open]);

  return (
    <Frame current={QUESTIONS}>
      <article>
        <Back />
        <h1>{tr("Questions and problems")}</h1>
        <div className="guide-questions">
          {questions.map((question) => {
            const id = anchorOf(question);
            return (
              <details key={id} id={id} open={open === id || undefined}>
                <summary>{question.ask[language]}</summary>
                <QuestionBody question={question} site={site} />
              </details>
            );
          })}
        </div>
      </article>
    </Frame>
  );
}

/** All of it, one topic after another: to print, or to save and pass on. */
export function GuideAll({ site }: Place) {
  const { language } = useLanguage();
  return (
    <Frame side={false}>
      <div className="guide-all">
        <div className="guide-cover">
          <h1>{tr("How to use Suqe")}</h1>
          <p>{tr("Short steps with pictures, for everyone who works in the shop.")}</p>
          <button type="button" className="no-print" onClick={() => window.print()}>
            {tr("Print")}
          </button>
          <nav className="guide-contents" aria-label={tr("All topics")}>
            {groups.map((group) => (
              <div key={group.title.en}>
                <h3>{group.title[language]}</h3>
                <ul>
                  {group.topics.map((topic) => (
                    <li key={topic.slug}>
                      <a href={`#${topic.slug}`}>{topic.title[language]}</a>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
            <div>
              <h3>
                <a href={`#${QUESTIONS}`}>{tr("Questions and problems")}</a>
              </h3>
            </div>
          </nav>
        </div>
        {groups.flatMap((group) =>
          group.topics.map((topic) => (
            <article key={topic.slug} id={topic.slug}>
              <p className="guide-group">{group.title[language]}</p>
              <h1>{topic.title[language]}</h1>
              <TopicBody topic={topic} site={site} onePage />
            </article>
          )),
        )}
        <article id={QUESTIONS}>
          <h1>{tr("Questions and problems")}</h1>
          <div className="guide-questions">
            {questions.map((question) => (
              <section key={question.ask.en}>
                <h3>{question.ask[language]}</h3>
                <QuestionBody question={question} site={site} onePage />
              </section>
            ))}
          </div>
        </article>
      </div>
    </Frame>
  );
}

/** An address the guide does not have: an old link, or one typed wrong. */
export function GuideMissing() {
  return (
    <Frame side={false}>
      <div className="guide-hero">
        <h1>{tr("This page is not in the guide")}</h1>
        <p>
          <Link href="/guide">{tr("See all topics")}</Link>
        </p>
      </div>
    </Frame>
  );
}
