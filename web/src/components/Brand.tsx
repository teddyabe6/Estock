/**
 * ሱቄ's mark — a shop front in an amber rounded square — and the name beside
 * it: in Ethiopic first, as its people say it, and in Latin letters under it.
 * The same mark the videos and the closing cards carry.
 */

export function BrandMark({ size = 32 }: { size?: number }) {
  return (
    <svg
      className="brand-mark"
      width={size}
      height={size}
      viewBox="0 0 48 48"
      aria-hidden="true"
      focusable="false"
    >
      <rect x="1" y="1" width="46" height="46" rx="13" fill="#fbbf24" />
      <path d="M10 18 L13.5 11 H34.5 L38 18 Z" fill="#0c5650" />
      <path
        d="M10 18 H38 V20.5 A4.67 4.67 0 0 1 28.67 20.5 A4.67 4.67 0 0 1 19.33 20.5 A4.67 4.67 0 0 1 10 20.5 Z"
        fill="#0c5650"
      />
      <rect x="12.5" y="24.5" width="23" height="13.5" rx="2" fill="none" stroke="#0c5650" strokeWidth="2.6" />
      <rect x="21" y="29" width="6" height="9" rx="1" fill="#0c5650" />
    </svg>
  );
}

/** The mark with the name: ሱቄ, and Suqe beneath it. */
export function BrandLockup({ size = 34 }: { size?: number }) {
  return (
    <span className="brand-lockup">
      <BrandMark size={size} />
      <span className="brand-words">
        <span className="brand-name" lang="am">
          ሱቄ
        </span>
        <span className="brand-latin" lang="en">
          Suqe
        </span>
      </span>
    </span>
  );
}
