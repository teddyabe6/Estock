import { NextResponse, type NextRequest } from "next/server";

import { LANGUAGE_COOKIE, LANGUAGE_PARAM, isLanguage } from "@/lib/language";

/**
 * A page asked for in a language: /guide/sell?lang=am.
 *
 * The phone app opens the guide and the policies this way, and so does a
 * link passed on in Telegram: the browser it opens in is mostly set to
 * English, whatever its owner reads. The choice is put in the cookie before
 * the page is drawn, so the first thing seen is already in that language.
 */
export function middleware(request: NextRequest) {
  const asked = request.nextUrl.searchParams.get(LANGUAGE_PARAM);
  if (!isLanguage(asked)) {
    if (request.nextUrl.pathname.startsWith("/d/") && !request.cookies.has(LANGUAGE_COOKIE)) {
      // A shop's customer, out of a message from the shop: most read Amharic,
      // on a phone set to English. Only drawn in it, not chosen for them: the
      // page turns to the language they were written to in once it knows it.
      request.cookies.set(LANGUAGE_COOKIE, "am");
      return NextResponse.next({ request });
    }
    return NextResponse.next();
  }
  request.cookies.set(LANGUAGE_COOKIE, asked);
  const response = NextResponse.next({ request });
  response.cookies.set(LANGUAGE_COOKIE, asked, { path: "/", maxAge: 31_536_000, sameSite: "lax" });
  return response;
}

/** The pages anybody may read, which are the ones linked to from outside. */
export const config = {
  matcher: ["/guide/:path*", "/privacy", "/terms", "/delete-account", "/d/:path*"],
};
