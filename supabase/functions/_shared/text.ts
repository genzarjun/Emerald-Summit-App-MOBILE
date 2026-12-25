// Shortening text without cutting an emoji in half: half of one isn't valid
// text, and Google refuses a push that has it.

export function shorten(text: string, max: number): string {
  const chars = Array.from(text);
  return chars.length > max ? `${chars.slice(0, max - 1).join("").trimEnd()}…` : text;
}

/**
 * The part of a message a push shows: the first paragraph, up to 200
 * characters. The bell has all of it.
 */
export function pushBody(body: string): string {
  return shorten(body.split(/\n\s*\n/).map((p) => p.trim()).find((p) => p.length > 0) ?? "", 200);
}
