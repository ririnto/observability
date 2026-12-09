import { existsSync, readFileSync, statSync } from "node:fs";
import path from "node:path";

import type { Rule } from "markdownlint";

import { headingAnchors, links, maskCode } from "./markdown-links.ts";

const anchors = new Map<string, Set<string>>();
const anchorsOf = (file: string): Set<string> => {
  let found = anchors.get(file);
  if (found === undefined) {
    found = headingAnchors(maskCode(readFileSync(file, "utf-8")));
    anchors.set(file, found);
  }
  return found;
};

/**
 * Reports relative links and anchors that do not resolve from the document.
 */
export default {
  description: "Relative links and anchors must resolve",
  function({ lines, name }, onError) {
    const masked = maskCode(lines.join("\n"));
    const source = path.resolve(process.cwd(), name);
    for (const { line, target } of links(masked)) {
      if (!/^[a-z][a-z0-9+.-]*:/iu.test(target)) {
        const hash = target.indexOf("#");
        const linkPath = hash === -1 ? target : target.slice(0, hash);
        const anchor = hash === -1 ? "" : target.slice(hash + 1);
        const destination =
          linkPath === ""
            ? source
            : path.resolve(path.dirname(source), decodeURIComponent(linkPath));
        const detail = linkPath === "" ? `#${anchor}` : linkPath;
        if (existsSync(destination)) {
          if (
            linkPath !== "" &&
            target.endsWith("/") &&
            !statSync(destination).isDirectory()
          ) {
            onError({
              lineNumber: line,
              detail: `${detail} is not a directory`
            });
          }
          if (
            anchor !== "" &&
            destination.endsWith(".md") &&
            !anchorsOf(destination).has(decodeURIComponent(anchor))
          ) {
            onError({
              lineNumber: line,
              detail: `${detail} has no heading ${anchor}`
            });
          }
        } else {
          onError({
            lineNumber: line,
            detail: `${detail} does not exist`
          });
        }
      }
    }
  },
  names: ["docs/links-resolve"],
  parser: "none",
  tags: ["docs", "links"]
} satisfies Rule;
