/**
 * Scout digest: the pure core of extensions/scout-pane.ts. Picks what a pane
 * scout returns from its session branch; the extension does the file writes.
 *
 * A read scout returns every finished answer (stopReason "stop") since the last
 * user message, in order: a late custom message (pi-web-access's
 * web-search-content-ready) gets a short second reply that must not replace the
 * first. A worker returns its last reply only: worker-sensors.ts sends a retry
 * as a custom message, and the report after it supersedes the one before.
 */

/** The slice of pi's session entry this module reads. */
export interface DigestEntry {
  type: string;
  message?: {
    role?: string;
    content?: unknown;
    stopReason?: string;
    errorMessage?: string;
  };
}

export interface Digest {
  text: string;
  /** The last turn errored or was aborted, or there was none: exit 1. */
  failed: boolean;
}

function textOf(content: unknown): string {
  if (!Array.isArray(content)) return "";
  return content
    .flatMap((c: unknown) =>
      typeof c === "object" &&
      c !== null &&
      "type" in c &&
      c.type === "text" &&
      "text" in c &&
      typeof c.text === "string"
        ? [c.text]
        : [],
    )
    .join("");
}

export function pickDigest(
  entries: readonly DigestEntry[],
  worker: boolean,
): Digest {
  let last: DigestEntry["message"];
  let answers: string[] = [];
  for (const e of entries) {
    if (e.type !== "message" || !e.message) continue;
    if (e.message.role === "user") answers = [];
    if (e.message.role !== "assistant") continue;
    last = e.message;
    const text = textOf(e.message.content);
    if (e.message.stopReason === "stop" && text) answers.push(text);
  }
  const text = textOf(last?.content);
  const failed =
    !last || last.stopReason === "error" || last.stopReason === "aborted";
  if (failed)
    return {
      failed,
      text:
        text ||
        (last?.errorMessage ?? `pi stopped: ${last?.stopReason ?? "no reply"}`),
    };
  // A last turn that ended otherwise (length) has no "stop" answer to join.
  if (worker || answers.length === 0) return { failed, text };
  return { failed, text: answers.join("\n\n") };
}
