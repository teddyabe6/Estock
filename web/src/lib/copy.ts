/**
 * Put [text] where the next paste takes it from, and say whether it is there.
 *
 * A browser has a clipboard to write to only on a page it trusts (https), and
 * an old one not at all; there it is done as it was before, by selecting the
 * text in a box and copying that.
 */
export async function copyText(text: string): Promise<boolean> {
  try {
    if (navigator.clipboard) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // Refused: the old way may still be let.
  }
  const box = document.createElement("textarea");
  box.value = text;
  box.setAttribute("readonly", "");
  box.style.position = "fixed";
  box.style.opacity = "0";
  // Inside an open dialog, or what is selected outside it is not taken.
  (document.querySelector("dialog[open]") ?? document.body).appendChild(box);
  box.select();
  try {
    return document.execCommand("copy");
  } catch {
    return false;
  } finally {
    box.remove();
  }
}
