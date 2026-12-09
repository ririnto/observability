import { readFileSync, statSync } from "node:fs";
import path from "node:path";

import GithubSlugger from "github-slugger";
import MarkdownIt from "markdown-it";
import type { MicromarkToken, Rule } from "markdownlint";

const markdown = new MarkdownIt({ html: true });

const tokensOf = function* walkTokens(
  tokens: readonly MicromarkToken[]
): Generator<MicromarkToken> {
  for (const token of tokens) {
    yield token;
    yield* walkTokens(token.children);
  }
};

const headingAnchors = (source: string): Set<string> => {
  const slugger = new GithubSlugger();
  const anchors = new Set(["top"]);
  const tokens = markdown.parse(source, {});
  for (const [index, token] of tokens.entries()) {
    if (token.type === "heading_open") {
      const text = tokens
        .at(index + 1)
        ?.children?.filter(
          ({ type }) => type === "text" || type === "code_inline"
        )
        .map(({ content }) => content)
        .join("");
      if (text !== undefined && text !== "") {
        anchors.add(slugger.slug(text));
      }
    }
  }
  return anchors;
};

const resolveDestination = (target: string, source: string) => {
  const [locator = "", ...fragments] = target.split("#");
  const fragment = fragments.join("#");
  const pathname = locator.split("?", 1).at(0) ?? "";
  try {
    const decoded = decodeURIComponent(pathname);
    if (decoded.includes("\0")) {
      return { error: `${target} contains an invalid path` };
    }
    return {
      anchor: decodeURIComponent(fragment),
      destination:
        decoded === "" ? source : path.resolve(path.dirname(source), decoded),
      fragment,
      pathname
    };
  } catch (error) {
    if (!(error instanceof URIError)) {
      throw error;
    }
    return { error: `${target} contains invalid URL encoding` };
  }
};

const destinationError = (
  target: string,
  source: string,
  lines: readonly string[],
  anchors: Map<string, Set<string>>
): string | undefined => {
  const resolved = resolveDestination(target, source);
  if (resolved.error !== undefined) {
    return resolved.error;
  }
  const { anchor, destination, fragment, pathname } = resolved;
  const info =
    pathname === ""
      ? undefined
      : statSync(destination, { throwIfNoEntry: false });
  if (pathname !== "" && info === undefined) {
    return `${pathname} does not exist`;
  }
  if (pathname.endsWith("/") && info?.isDirectory() !== true) {
    return `${pathname} is not a directory`;
  }
  const isMarkdown = info?.isFile() === true && /\.md$/iu.test(destination);
  if (anchor === "" || (destination !== source && !isMarkdown)) {
    return undefined;
  }
  let known = anchors.get(destination);
  if (known === undefined) {
    known = headingAnchors(
      destination === source
        ? lines.join("\n")
        : readFileSync(destination, "utf-8")
    );
    anchors.set(destination, known);
  }
  if (!known.has(anchor)) {
    return `${pathname === "" ? `#${fragment}` : pathname} has no heading ${fragment}`;
  }
  return undefined;
};

/**
 * Reports relative links and anchors that do not resolve from the document.
 */
export default {
  description: "Relative links and anchors must resolve",
  function({ name, lines, parsers }, onError) {
    const source = path.resolve(process.cwd(), name);
    const anchors = new Map<string, Set<string>>();
    for (const token of tokensOf(parsers.micromark.tokens)) {
      if (
        token.type !== "resourceDestinationString" &&
        token.type !== "definitionDestinationString"
      ) {
        continue;
      }
      const target = markdown.utils.unescapeAll(token.text);
      if (/^(?:[a-z][a-z0-9+.-]*:|\/)/iu.test(target)) {
        continue;
      }
      const detail = destinationError(target, source, lines, anchors);
      if (detail !== undefined) {
        onError({ lineNumber: token.startLine, detail });
      }
    }
  },
  names: ["docs/links-resolve"],
  parser: "micromark",
  tags: ["docs", "links"]
} satisfies Rule;
