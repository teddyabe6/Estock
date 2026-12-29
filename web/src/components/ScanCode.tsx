/** The empty edge a camera needs around the code, in its own dots. */
const EDGE = 4;

/**
 * A scan code (QR) from the server's rows of ones and zeros.
 *
 * Always black on white, also in the dark: some cameras read no other.
 */
export function ScanCode({ rows, label }: { rows: string[]; label: string }) {
  const side = rows.length + 2 * EDGE;
  const dots = rows
    .map((row, y) =>
      [...row.matchAll(/1+/g)]
        .map((run) => `M${EDGE + run.index} ${EDGE + y}h${run[0].length}v1h-${run[0].length}z`)
        .join(""),
    )
    .join("");
  return (
    <svg
      className="scan-code"
      viewBox={`0 0 ${side} ${side}`}
      shapeRendering="crispEdges"
      role="img"
      aria-label={label}
    >
      <path fill="#fff" d={`M0 0h${side}v${side}H0z`} />
      <path fill="#000" d={dots} />
    </svg>
  );
}
