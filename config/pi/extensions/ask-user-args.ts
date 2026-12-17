/**
 * OpenAI models (Copilot GPT, Sol) fill in every field of a tool's schema. One
 * shape pi-ask-user still rejects, so the model resends the same call until the
 * turn runs out: one question padded into `questions` to reach the 2-entry
 * minimum, with a blank entry or the same question twice (seen from
 * github-copilot/gpt-6-luna). Top-level fields beside a real batch are no longer
 * a problem: pi-ask-user 0.17.2 ignores them (edlsh/pi-ask-user#88, closed
 * 2026-10-30; index.ts normalizeBatchQuestions), so a real batch passes through.
 *
 * Before ask_user runs, this drops blank and repeated entries; a single entry left
 * over becomes a plain single question.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const isEmpty = (value: unknown) =>
  value == null || value === "" || (Array.isArray(value) && value.length === 0);
const ENTRY_FIELDS = [
  "context",
  "options",
  "allowMultiple",
  "allowFreeform",
] as const;

export function normalizeAskArgs(input: Record<string, unknown>): void {
  if (!Array.isArray(input.questions)) return;
  const seen = new Set<string>();
  const entries = input.questions.filter(
    (entry): entry is Record<string, unknown> => {
      const text =
        typeof entry?.question === "string"
          ? entry.question.trim().toLowerCase()
          : "";
      if (!text || seen.has(text)) return false;
      seen.add(text);
      return true;
    },
  );
  if (entries.length < 2) {
    delete input.questions;
    const [only] = entries;
    if (!only) return;
    input.question = only.question;
    for (const field of ENTRY_FIELDS)
      if (!isEmpty(only[field])) input[field] = only[field];
    return;
  }
  input.questions = entries;
}

export default function askUserArgs(pi: ExtensionAPI): void {
  pi.on("tool_call", async (event) => {
    if (event.toolName === "ask_user")
      normalizeAskArgs(event.input as Record<string, unknown>);
  });
}
