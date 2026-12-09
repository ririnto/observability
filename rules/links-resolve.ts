import { readFileSync, statSync } from "node:fs";
import path from "node:path";

import GithubSlugger from "github-slugger";
import MarkdownIt from "markdown-it";
import type { MicromarkToken, Rule } from "markdownlint";

const markdown = new MarkdownIt({ html: true });

function* tokensOf(
  tokens: readonly MicromarkToken[]
): Generator<MicromarkToken> {
  for (const token of tokens) {
    yield token;
    yield* tokensOf(token.children);
  }
}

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
      if (text) {
        anchors.add(slugger.slug(text));
      }
    }
  }
  return anchors;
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
      const hash = target.indexOf("#");
      const locator = hash === -1 ? target : target.slice(0, hash);
      const fragment = hash === -1 ? "" : target.slice(hash + 1);
      const pathname = locator.split("?", 1).at(0) ?? "";
      const report = (detail: string) =>
        onError({ lineNumber: token.startLine, detail });
      let destination: string;
      let anchor: string;
      try {
        destination =
          pathname === ""
            ? source
            : path.resolve(path.dirname(source), decodeURIComponent(pathname));
        anchor = decodeURIComponent(fragment);
      } catch (error) {
        if (!(error instanceof URIError)) {
          throw error;
        }
        report(`${target} contains invalid URL encoding`);
        continue;
      }
      const detail = pathname === "" ? `#${fragment}` : pathname;
      const info =
        pathname === ""
          ? undefined
          : statSync(destination, { throwIfNoEntry: false });
      if (pathname !== "" && info === undefined) {
        report(`${detail} does not exist`);
      } else if (pathname.endsWith("/") && !info?.isDirectory()) {
        report(`${detail} is not a directory`);
      } else if (
        anchor !== "" &&
        (destination === source ||
          (info?.isFile() && /\.md$/iu.test(destination)))
      ) {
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
          report(`${detail} has no heading ${fragment}`);
        }
      }
    }
  },
  names: ["docs/links-resolve"],
  parser: "micromark",
  tags: ["docs", "links"]
} satisfies Rule;
