/**
 * Context bar — one-line footer: cwd and branch on the left; cache, context bar,
 * model and cost on the right.
 *
 * Based on pi-context-bar 0.1.0 (github.com/Pringled/pi-extensions, MIT,
 * Copyright (c) Thomas van Dongen). Changes from upstream:
 * - The bar fills against pi-blackhole's compaction trigger (compactAfterTokens in
 *   its config), not the model window: with a 1M window the upstream bar sits at
 *   0 cells until ~60k and compaction fires at 21%. Missing or unreadable config
 *   falls back to the model window.
 * - The cwd folder name precedes the branch.
 * - cwd and branch sit flush left, the rest flush right with the cost last.
 * - Too narrow for one line (a half split), it wraps to two like pi's own footer
 *   instead of cutting off the cost: cwd and branch, then model and cost pinned
 *   top right; cache and context flush right below. Narrower still, the model
 *   name is cut before the cost, and the cache hit goes before the context.
 * - Shows the last request's cache-hit share, which pi's default footer had.
 * - Renders extension statuses (ctx.ui.setStatus, e.g. scout) on a line of
 *   their own under the footer; upstream dropped them.
 */
import type { AssistantMessage } from "@earendil-works/pi-ai";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

/** pi-blackhole's compaction trigger in tokens, or 0 when its config is missing, unreadable or unset. */
export function blackholeThreshold(
  agentDir: string = process.env.PI_CODING_AGENT_DIR?.trim() ||
    join(homedir(), ".pi", "agent"),
): number {
  let raw: unknown;
  try {
    raw = JSON.parse(
      readFileSync(
        join(agentDir, "pi-blackhole", "pi-blackhole-config.json"),
        "utf8",
      ),
    );
  } catch {
    return 0; // no usable config: the bar measures against the model window
  }
  const value =
    typeof raw === "object" && raw !== null
      ? (raw as Record<string, unknown>).compactAfterTokens
      : undefined;
  return typeof value === "number" && Number.isFinite(value) && value > 0
    ? value
    : 0;
}

const BAR_WIDTH = 10;
const MIN_BAR_WIDTH = 4;

function fmtTokens(n: number): string {
  if (n < 1000) return `${n}`;
  if (n < 10_000) return `${(n / 1000).toFixed(1)}k`;
  if (n < 1_000_000) return `${Math.round(n / 1000)}k`;
  return `${Number((n / 1_000_000).toFixed(1))}M`;
}

export default function contextBar(pi: ExtensionAPI) {
  let redraw = () => {};
  pi.on("thinking_level_select", async () => redraw());

  pi.on("session_start", async (_event, ctx) => {
    const cap = blackholeThreshold();
    ctx.ui.setFooter((tui, theme, footerData) => {
      redraw = () => tui.requestRender();
      const unsub = footerData.onBranchChange(() => tui.requestRender());

      return {
        dispose: unsub,
        invalidate() {},
        render(width: number): string[] {
          let cost = 0;
          let last: AssistantMessage | undefined;
          for (const e of ctx.sessionManager.getBranch()) {
            if (e.type === "message" && e.message.role === "assistant") {
              last = e.message as AssistantMessage;
              cost += last.usage.cost.total;
            }
          }

          const contextUsage = ctx.getContextUsage();
          const used = contextUsage?.tokens ?? 0;
          const contextWindow =
            contextUsage?.contextWindow ?? ctx.model?.contextWindow ?? 0;
          const limit =
            cap > 0 && contextWindow > 0
              ? Math.min(contextWindow, cap)
              : cap > 0
                ? cap
                : contextWindow;
          const pctUsed =
            limit > 0 ? Math.min(100, Math.max(0, (used / limit) * 100)) : 0;
          const barColor =
            pctUsed >= 80 ? "error" : pctUsed >= 50 ? "warning" : "success";
          const bar = (size: number) => {
            const filled = Math.round((pctUsed / 100) * size);
            return (
              theme.fg(barColor, "▰".repeat(filled)) +
              theme.fg("dim", "▱".repeat(size - filled))
            );
          };

          const branch = footerData.getGitBranch();
          const cwdSeg = theme.fg("muted", `${basename(ctx.cwd)} `);
          const branchSeg = theme.fg(
            "mdLink",
            branch ? `⎇ ${branch}` : "no git",
          );
          // The thinking level only means something for models that can think
          // and it takes the colour of the editor rule; the names around it stay grey.
          const level = pi.getThinkingLevel();
          const thinking = ctx.model?.reasoning
            ? theme.fg("muted", " · ") +
              theme.getThinkingBorderColor(level)(level)
            : "";
          const modelSeg =
            theme.fg(
              "muted",
              `${ctx.model?.provider ?? "?"}/${ctx.model?.id ?? "none"}`,
            ) + thinking;
          // The model's full window in brackets when blackhole compacts below it
          const windowNote =
            contextWindow > limit
              ? theme.fg("dim", ` (${fmtTokens(contextWindow)})`)
              : "";
          const contextSeg = (barSize: number) =>
            `${bar(barSize)} ` +
            theme.fg("muted", `${fmtTokens(used)}/${fmtTokens(limit)}`) +
            windowNote +
            theme.fg(barColor, ` ${pctUsed.toFixed(0)}%`);

          let cacheSeg = "";
          if (last) {
            const u = last.usage;
            const prompt = u.input + u.cacheRead + u.cacheWrite;
            if (prompt > 0) {
              const hit = (u.cacheRead / prompt) * 100;
              cacheSeg = theme.fg(
                hit >= 90 ? "success" : hit >= 50 ? "warning" : "error",
                `cache ${hit.toFixed(0)}%`,
              );
            }
          }
          const costSeg = theme.fg("muted", `$${cost.toFixed(3)}`);

          const sep = theme.fg("dim", " │ ");
          const where = cwdSeg + branchSeg;
          const join = (...segs: string[]) => segs.filter(Boolean).join(sep);
          const right = (barSize: number) =>
            join(cacheSeg, contextSeg(barSize), modelSeg, costSeg);
          const meter = (barSize: number) =>
            join(cacheSeg, contextSeg(barSize));
          // Narrower still, the cache hit goes before the context does
          const lean = (barSize: number) => contextSeg(barSize);
          // Left flush left, right flush right, at least two spaces between
          const spread = (left: string, rightSide: string) =>
            left +
            " ".repeat(
              Math.max(2, width - visibleWidth(left) - visibleWidth(rightSide)),
            ) +
            rightSide;
          const oneLine = (barSize: number) => spread(where, right(barSize));
          // Shrink the bar before giving up the line
          const fitBar = (render: (barSize: number) => string) =>
            Math.max(
              MIN_BAR_WIDTH,
              BAR_WIDTH - Math.max(0, visibleWidth(render(BAR_WIDTH)) - width),
            );

          const lines: string[] = [];
          if (visibleWidth(oneLine(MIN_BAR_WIDTH)) <= width) {
            lines.push(oneLine(fitBar(oneLine)));
          } else {
            // Too narrow (a half split): two lines like pi's own footer. Where, model and cost on top, the meter below;
            // the cost stays pinned top right, so the model name is cut first, then the branch
            const room =
              width - visibleWidth(where) - 2 - visibleWidth(sep + costSeg);
            const model =
              room >= visibleWidth(modelSeg)
                ? modelSeg
                : room > 3
                  ? truncateToWidth(modelSeg, room)
                  : "";
            const pinned = model ? model + sep + costSeg : costSeg;
            const left = truncateToWidth(
              where,
              Math.max(0, width - 2 - visibleWidth(pinned)),
            );
            lines.push(truncateToWidth(spread(left, pinned), width));
            const fits =
              visibleWidth(meter(MIN_BAR_WIDTH)) <= width ? meter : lean;
            const bottom = truncateToWidth(fits(fitBar(fits)), width);
            lines.push(
              " ".repeat(Math.max(0, width - visibleWidth(bottom))) + bottom,
            );
          }

          const statuses = [
            ...footerData.getExtensionStatuses().values(),
          ].filter((s) => s.trim() !== "");
          if (statuses.length > 0)
            lines.push(
              truncateToWidth(statuses.join(theme.fg("dim", " · ")), width),
            );
          return lines;
        },
      };
    });
  });
}
