/**
 * A picture made small enough to send: at most `max` pixels on its longer
 * side. A logo straight off a phone camera can be several megabytes, which
 * is a slow proforma for a customer on mobile data, so it is shrunk here,
 * in the browser, before it is uploaded.
 *
 * Anything the browser cannot read is sent as it is; the server then says
 * what is wrong with it.
 */
export async function shrinkPicture(file: File, max = 600): Promise<{ blob: Blob; name: string }> {
  try {
    const bitmap = await createImageBitmap(file);
    const scale = Math.min(1, max / Math.max(bitmap.width, bitmap.height));
    if (scale === 1 && file.size <= 500 * 1024) {
      bitmap.close();
      return { blob: file, name: file.name };
    }
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    canvas.getContext("2d")?.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    // A photo stays a JPEG; anything else becomes a PNG, which keeps a
    // transparent background transparent.
    const type = file.type === "image/jpeg" ? "image/jpeg" : "image/png";
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, type, 0.9));
    if (!blob) return { blob: file, name: file.name };
    return { blob, name: type === "image/jpeg" ? "logo.jpg" : "logo.png" };
  } catch {
    return { blob: file, name: file.name };
  }
}
