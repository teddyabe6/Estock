/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  // The production image runs Next's own small server with only the files it
  // needs (web/Dockerfile sets this); `npm run build` elsewhere is unchanged.
  output: process.env.NEXT_OUTPUT === "standalone" ? "standalone" : undefined,
  // No "X-Powered-By: Next.js" on every answer.
  poweredByHeader: false,
  // The API base URL is read in the browser, so it must be a NEXT_PUBLIC_ value.
  env: {
    NEXT_PUBLIC_API_BASE_URL:
      process.env.NEXT_PUBLIC_API_BASE_URL ?? "http://localhost:8000/api/v1",
  },
  // The guide's pictures carry a mark of what is in them (?v=, put there by
  // src/lib/guide/index.ts), so a phone pays for each one once and keeps it.
  headers: async () => [
    {
      source: "/guide-shots/:path*",
      has: [{ type: "query", key: "v" }],
      headers: [{ key: "Cache-Control", value: "public, max-age=31536000, immutable" }],
    },
  ],
};

export default nextConfig;
