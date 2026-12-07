/**
 * Scout pane — loaded only by bin/scout when it runs the child as an
 * interactive pi in a kitty tab instead of `pi -p`. When the run settles idle,
 * it writes the digest to SCOUT_DIGEST and exits. For a read scout the digest is
 * every finished answer since the last user message, joined by a blank line, so
 * a reply to a late custom message is appended, not swapped in; for a worker
 * (PI_WORKER_SPEC set) it is the last assistant text (lib/scout-digest.ts). If
 * the last turn errored or was aborted (or there is none), it also writes 1 to
 * SCOUT_PANE_RC, since exiting the TUI is rc 0.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { writeFileSync } from "node:fs";
import { pickDigest } from "../lib/scout-digest.ts";

export default function (pi: ExtensionAPI) {
  const digest = process.env.SCOUT_DIGEST;
  if (!digest) return;
  pi.on("agent_settled", async (_event, ctx) => {
    if (!ctx.isIdle()) return;
    const { text, failed } = pickDigest(
      ctx.sessionManager.getBranch(),
      Boolean(process.env.PI_WORKER_SPEC),
    );
    writeFileSync(digest, text.endsWith("\n") ? text : `${text}\n`);
    if (failed && process.env.SCOUT_PANE_RC)
      writeFileSync(process.env.SCOUT_PANE_RC, "1\n");
    ctx.shutdown();
  });
}
