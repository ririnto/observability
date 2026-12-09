/**
 * Reports the script when its extension is neither TypeScript nor plain JavaScript and the allowlist has no reason.
 */
export const violation = (
  file: string,
  allowlist: Readonly<Record<string, string>>
): string | undefined =>
  /\.[cm]js$/u.test(file) && allowlist[file] === undefined ? file : undefined;

const isStringRecord = (value: unknown): value is Record<string, string> =>
  typeof value === "object" &&
  value !== null &&
  Object.values(value).every((reason) => typeof reason === "string");

interface Context {
  readonly cwd: string;
  readonly filename: string;
  readonly options: readonly unknown[];
  report: (diagnostic: {
    data: { file: string };
    loc: { column: number; line: number };
    messageId: string;
  }) => void;
}

export default {
  meta: { name: "typescript-scripts" },
  rules: {
    "no-cjs-mjs": {
      meta: {
        docs: { description: "Scripts are TypeScript unless allowlisted." },
        messages: {
          typescript:
            "Use a TypeScript script, or record the reason for {{file}} under allow in oxlint.config.ts."
        },
        schema: [
          {
            additionalProperties: false,
            properties: {
              allow: {
                additionalProperties: { type: "string" },
                type: "object"
              }
            },
            type: "object"
          }
        ],
        type: "suggestion"
      },
      create: (context: Context) => {
        const first: unknown = context.options[0];
        const allowValue =
          typeof first === "object" && first !== null && "allow" in first
            ? first.allow
            : undefined;
        const allow = isStringRecord(allowValue) ? allowValue : {};
        const file = context.filename
          .slice(context.cwd.length + 1)
          .replaceAll("\\", "/");
        return {
          Program: () => {
            if (violation(file, allow) !== undefined) {
              context.report({
                data: { file },
                loc: { column: 1, line: 1 },
                messageId: "typescript"
              });
            }
          }
        };
      }
    }
  }
};
