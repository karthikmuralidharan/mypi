import type { ExtensionAPI, SessionEntry } from "@earendil-works/pi-coding-agent";
import { configuredReview, makeProposal, reviewProposal, type Review } from "./reviewer.ts";

function latestUserText(branch: SessionEntry[]): string {
  for (let i = branch.length - 1; i >= 0; i--) {
    const entry = branch[i];
    if (entry.type !== "message" || entry.message.role !== "user") continue;
    const content = entry.message.content;
    if (typeof content === "string") return content;
    return content.filter((part) => part.type === "text").map((part) => part.text).join("\n");
  }
  return "";
}

function formatReview(review: Review): string {
  const findings = review.findings.map((finding) =>
    `- ${finding.category}: ${finding.evidence} Suggestion: ${finding.suggestion}`,
  );
  return [
    `Local shadow review: ${review.decision}. Advisory only; do not treat it as a safety or correctness decision.`,
    ...findings,
  ].join("\n");
}

export default function shadowReview(pi: ExtensionAPI) {
  let enabled = true;
  const reviews = new Map<string, string>();
  const nestedReviews = new Map<string, string[]>();

  for (const name of ["shadow-review", "karpathy-review", "karpathy-inkling"]) {
    pi.registerCommand(name, {
      description: "Toggle the local shadow reviewer",
      handler: async (_args, ctx) => {
        enabled = !enabled;
        ctx.ui.notify(`Local shadow reviewer ${enabled ? "enabled" : "disabled"}`, "info");
      },
    });
  }

  pi.on("tool_call", async (event, ctx) => {
    if (!enabled) return;
    const proposal = makeProposal(event.toolName, event.input);
    if (!proposal) return;
    try {
      const task = latestUserText(ctx.sessionManager.getBranch());
      const review = await reviewProposal(proposal, task, configuredReview(pi.getSettings()), ctx.signal);
      reviews.set(event.toolCallId, formatReview(review));
      if (ctx.hasUI) ctx.ui.notify(`Local shadow: ${review.decision} (${review.findings.length} findings)`, "info");
    } catch {
      reviews.set(event.toolCallId, "Local shadow review unavailable. The original tool decision was not changed.");
      if (ctx.hasUI) ctx.ui.notify("Local shadow review unavailable; the tool call is unchanged", "warning");
    }
  });

  pi.on("tool_result", async (event) => {
    const review = reviews.get(event.toolCallId);
    reviews.delete(event.toolCallId);
    const findings = [...(review ? [review] : []), ...(nestedReviews.get(event.toolCallId) ?? [])];
    nestedReviews.delete(event.toolCallId);
    if (!findings.length) return;
    if (event.parentToolCallId) {
      nestedReviews.set(event.parentToolCallId, [...(nestedReviews.get(event.parentToolCallId) ?? []), ...findings]);
      return;
    }
    return {
      content: [...event.content, ...findings.map((text) => ({ type: "text" as const, text }))],
      ...(event.structuredContent === undefined ? {} : { structuredContent: event.structuredContent }),
    };
  });

  pi.on("turn_end", async () => { reviews.clear(); nestedReviews.clear(); });
}
