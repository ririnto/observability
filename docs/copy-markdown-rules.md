# Copy the Markdown rules

The Markdownlint rules under `rules/` came from the `tooling/pnpm` profile and are maintained here.
To copy them into another repository, take the files below and merge the matching entries from [`.markdownlint-cli2.jsonc`](../.markdownlint-cli2.jsonc) into that repository's configuration.

| Rule | Files |
| --- | --- |
| `docs/links-resolve` | `links-resolve.ts` and `markdown-links.ts` |
| `docs/no-box-drawing` | `no-box-drawing.ts` and `no-box-drawing.LICENSE` |
| `docs/no-em-dash` | `no-em-dash.ts`, `markdown-prose.ts`, and `no-em-dash.LICENSE` |
| `docs/prose-format` | `prose-format.ts` and `prose-format.LICENSE` |

When migrating the former box search-replace setup, remove its box entry and remove the plugin registration and dependency if no other search-replace rules use them.

## Coverage

- `docs/links-resolve` checks that relative links and images exist and that each `#anchor` matches a GitHub heading in the target document.
  It skips external URLs, code, and anchors into non-Markdown files.
- `docs/prose-format` checks English sentence and semicolon joins in headings, paragraphs, and individual table cells.
  It skips Markdown code, links, and frontmatter, and leaves Korean prose alone.
- `docs/no-box-drawing` checks U+2500 through U+257F in Markdown source, including code.
  Use `+--` and `|` for ASCII trees.
- `docs/no-em-dash` checks paragraphs, list items, and GitHub alerts.
  It skips headings, literal quotations, ordinary block quotes, Markdown code spans and blocks, links and images, frontmatter, license files, and documents marked as generated.
  Inline HTML `<code>` contents are checked as prose.

## Verify the copy

Run the target repository's Markdownlint command.
[The rule tests](../tests/markdown/markdown-rules.test.ts) exercise each rule against fixtures and are specific to this repository's layout.
