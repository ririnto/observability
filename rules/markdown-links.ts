const fenceMarker = /^ {0,3}(?<marker>`{3,}|~{3,})/u;
const heading = /^ {0,3}#{1,6}[ \t]+(?<text>.+?)(?:[ \t]+#+)?[ \t]*$/gmu;
const link = /!?\[[^\]]*\]\((?<target>[^)\s]+)(?:[ \t]+"[^"]*")?\)/gu;
const linkText = /\[(?<text>[^\]]*)\]\([^)]*\)/gu;
const punctuation =
  /[\u0021-\u002C\u002E/\u003A-\u0040\u005B-\u005E\u0060\u007B-\u007E]/gu;

/**
 * Masks fenced blocks and code spans while preserving line and column positions.
 */
export const maskCode = (markdown: string): string => {
  let fence: string | undefined;
  const lines = markdown.split("\n").map((line) => {
    const marker = fenceMarker.exec(line)?.groups?.marker;
    if (marker !== undefined) {
      if (fence === undefined) {
        fence = marker;
      } else if (marker === fence) {
        fence = undefined;
      }
      return "";
    }
    return fence === undefined ? line : "";
  });
  return lines
    .join("\n")
    .replaceAll(/(?<ticks>`+)[^\n]*?\k<ticks>/gu, (span) =>
      span.replaceAll(/[^\n]/gu, " ")
    );
};

/**
 * Derives the GitHub anchor of one heading.
 */
export const slugify = (text: string): string =>
  text
    .trim()
    .toLowerCase()
    .replaceAll(linkText, "$<text>")
    .replaceAll(punctuation, "")
    .replaceAll(/\s/gu, "-");

/**
 * Lists the anchors that GitHub generates for the headings of a masked document.
 */
export const headingAnchors = (masked: string): Set<string> => {
  const anchors = new Set<string>();
  const counts = new Map<string, number>();
  for (const match of masked.matchAll(heading)) {
    const base = slugify(match.groups?.text ?? "");
    const count = counts.get(base) ?? 0;
    counts.set(base, count + 1);
    anchors.add(count === 0 ? base : `${base}-${count}`);
  }
  return anchors;
};

export interface Link {
  readonly line: number;
  readonly target: string;
}

/**
 * Lists inline links and images of a masked document with their source lines.
 */
export const links = (masked: string): Link[] =>
  [...masked.matchAll(link)].map((match) => ({
    line: masked.slice(0, match.index).split("\n").length,
    target: match.groups?.target ?? ""
  }));
