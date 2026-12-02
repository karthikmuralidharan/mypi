import assert from "node:assert/strict";
import { createServer } from "node:http";
import { afterEach, test } from "node:test";
import extension from "./index.ts";
import { configuredReview, makeProposal, parseReview, reviewProposal } from "./reviewer.ts";

const originalFetch = globalThis.fetch;
afterEach(() => { globalThis.fetch = originalFetch; });

const longWrite = { path: "src/example.py", content: Array(201).fill("pass").join("\n") };
const edits = Array.from({ length: 6 }, (_, i) => ({ oldText: `old${i}`, newText: `new${i}` }));
const ollama = { baseUrl: "http://127.0.0.1:11434/v1", model: "model" };
const omlx = { baseUrl: "http://127.0.0.1:8000/v1", model: "test-model" };
const allow = JSON.stringify({ decision: "allow", findings: [] });
const revise = JSON.stringify({ decision: "revise", findings: [{ category: "complexity", evidence: "One caller uses the wrapper.", suggestion: "Inline the wrapper." }] });

function respond(content: string, doneReason = "stop") {
  globalThis.fetch = async () => new Response(JSON.stringify({ choices: [{ message: { content }, finish_reason: doneReason }] }), { status: 200 });
}

test("every source write and edit is reviewed", () => {
  assert.equal(makeProposal("write", { path: "src/a.py", content: "x" })?.tool, "write");
  assert.equal(makeProposal("write", { path: "src/a.py", content: "" })?.tool, "write");
  assert.equal(makeProposal("edit", { path: "src/a.py", edits: edits.slice(0, 1) })?.tool, "edit");
  assert.equal(makeProposal("edit", { path: "src/a.py", edits: [] }), null);
  assert.equal(makeProposal("write", { ...longWrite, path: ".env" }), null);
  assert.equal(makeProposal("write", { ...longWrite, path: "vendor/example.py" }), null);
  assert.equal(makeProposal("write", { ...longWrite, path: "README.md" }), null);
  assert.equal(makeProposal("write", longWrite)?.tool, "write");
  assert.equal(makeProposal("edit", { path: "src/a.py", edits })?.tool, "edit");
});

test("validate and categorize the local model's output", () => {
  assert.deepEqual(parseReview(allow), { decision: "allow", findings: [] });
  assert.equal(parseReview(revise).decision, "revise");
  for (const category of ["readability", "simplicity", "composability", "testability", "surgical", "ambiguity"]) {
    const result = parseReview(JSON.stringify({ decision: "revise", findings: [{ category, evidence: "visible", suggestion: "change" }] }));
    assert.equal(result.findings[0].category, category);
  }
  for (const [oldCategory, category] of [["complexity", "simplicity"], ["composition", "composability"], ["verification", "testability"]]) {
    const result = parseReview(JSON.stringify({ decision: "revise", findings: [{ category: oldCategory, evidence: "visible", suggestion: "change" }] }));
    assert.equal(result.findings[0].category, category);
  }
  for (const bad of ["not json", '{"decision":"revise","findings":[]}', '{"decision":"allow","findings":[{"category":"unknown","evidence":"x","suggestion":"y"}]}']) {
    assert.throws(() => parseReview(bad));
  }
});

test("truncated or missing context cannot produce allow", async () => {
  respond(allow);
  const proposal = makeProposal("write", longWrite)!;
  assert.equal((await reviewProposal(proposal, "  ", ollama)).decision, "uncertain");
  assert.equal((await reviewProposal({ ...proposal, truncated: true }, "task", ollama)).decision, "uncertain");
  assert.equal((await reviewProposal(proposal, "task", ollama)).decision, "allow");
});

test("the review model comes from Pi settings", async () => {
  assert.deepEqual(configuredReview({}), { ...ollama, model: "inkling-2-mini:latest" });
  assert.equal(configuredReview({ shadowReview: {} }).model, "inkling-2-mini:latest");
  assert.equal(configuredReview({ shadowReview: { model: "  " } }).model, "inkling-2-mini:latest");
  assert.deepEqual(configuredReview({ shadowReview: { baseUrl: "http://127.0.0.1:8000/v1/", model: "test-model" } }), omlx);
  assert.equal(configuredReview({ karpathyReview: { model: "legacy" } }).model, "legacy");
  assert.equal(configuredReview({ shadowReview: { model: "new" }, karpathyReview: { model: "legacy" } }).model, "new");
  assert.equal(configuredReview({ shadowReview: { reasoningEffort: "low" } }).reasoningEffort, "low");
  assert.throws(() => configuredReview({ shadowReview: { reasoningEffort: "invalid" } }));
  assert.throws(() => configuredReview({ shadowReview: { model: 42 } }));
  assert.throws(() => configuredReview({ shadowReview: "invalid" }));
  assert.throws(() => configuredReview({ shadowReview: { baseUrl: "https://remote.example/v1" } }));
  assert.throws(() => configuredReview({ shadowReview: { baseUrl: "http://user:pass@localhost/v1" } }));
  const models: string[] = [];
  globalThis.fetch = async (_url, options) => {
    models.push(JSON.parse(String(options?.body)).model);
    return new Response(JSON.stringify({ choices: [{ message: { content: allow }, finish_reason: "stop" }] }), { status: 200 });
  };
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: () => {}, getSettings: () => ({ shadowReview: { model: "  qwen3.5:9b  " } }) } as never);
  const ctx = { hasUI: false, sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "task" } }] } };
  assert.equal(await hooks.get("tool_call")!({ toolName: "write", toolCallId: "one", input: longWrite }, ctx), undefined);
  assert.deepEqual(models, ["qwen3.5:9b"]);
});

test("OpenAI-compatible server sends and reads chat completions", async () => {
  let captured: { url: string; request: Record<string, unknown>; redirect: unknown } | undefined;
  globalThis.fetch = async (url, options) => {
    captured = { url: String(url), request: JSON.parse(String(options?.body)), redirect: options?.redirect };
    return new Response(JSON.stringify({ choices: [{ finish_reason: "stop", message: { content: revise } }] }), { status: 200 });
  };
  const result = await reviewProposal(makeProposal("write", longWrite)!, "task", { ...omlx, reasoningEffort: "low" });
  assert.equal(result.decision, "revise");
  assert.equal(captured?.url, "http://127.0.0.1:8000/v1/chat/completions");
  assert.equal(captured?.request.model, "test-model");
  assert.equal(captured?.request.max_tokens, 900);
  assert.equal(captured?.request.reasoning_effort, "low");
  assert.equal(captured?.request.stream, false);
  assert.equal(captured?.redirect, "error");
  assert.equal("options" in captured!.request, false);
  const prompt = (captured!.request.messages as Array<{ content: string }>)[0].content;
  assert.match(prompt, /against the Coding Guidelines/);
  assert.doesNotMatch(prompt, /Karpathy/);
  for (const category of ["readability", "simplicity", "composability", "testability"]) assert.match(prompt, new RegExp(category));
});

test("a local OpenAI-compatible server is called over HTTP", async () => {
  let requestPath = "";
  let requestBody = "";
  const server = createServer((request, response) => {
    requestPath = request.url || "";
    request.on("data", (chunk) => { requestBody += chunk; });
    request.on("end", () => {
      response.setHeader("Content-Type", "application/json");
      response.end(JSON.stringify({ choices: [{ finish_reason: "stop", message: { content: allow } }] }));
    });
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  try {
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    const config = configuredReview({ shadowReview: { baseUrl: `http://127.0.0.1:${address.port}/v1`, model: "test" } });
    const result = await reviewProposal(makeProposal("write", longWrite)!, "task", config);
    assert.equal(result.decision, "allow");
    assert.equal(requestPath, "/v1/chat/completions");
    assert.equal("reasoning_effort" in JSON.parse(requestBody), false);
  } finally {
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
});

test("OpenAI-compatible server rejects truncated, malformed and error responses", async () => {
  const proposal = makeProposal("write", longWrite)!;
  for (const value of [
    { choices: [{ finish_reason: "length", message: { content: allow } }] },
    { choices: [] },
    { choices: [{ finish_reason: "stop", message: { content: "not JSON" } }] },
  ]) {
    globalThis.fetch = async () => new Response(JSON.stringify(value), { status: 200 });
    await assert.rejects(reviewProposal(proposal, "task", omlx));
  }
  globalThis.fetch = async () => new Response("missing", { status: 404 });
  await assert.rejects(reviewProposal(proposal, "task", omlx), /HTTP 404/);
});

test("invalid model settings leave the original gate unchanged", async () => {
  let called = false;
  globalThis.fetch = async () => { called = true; throw new Error("unexpected request"); };
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: () => {}, getSettings: () => ({ shadowReview: { model: 42 } }) } as never);
  const ctx = { hasUI: false, sessionManager: { getBranch: () => [] } };
  assert.equal(await hooks.get("tool_call")!({ toolName: "write", toolCallId: "one", input: longWrite }, ctx), undefined);
  const output = await hooks.get("tool_result")!({ toolCallId: "one", content: [] });
  assert.match(output.content[0].text, /unavailable/);
  assert.equal(called, false);
});

test("an incomplete or failed model response is unavailable", async () => {
  respond('{"decision":', "length");
  const proposal = makeProposal("write", longWrite)!;
  await assert.rejects(reviewProposal(proposal, "task", ollama), /incomplete/);
  globalThis.fetch = async () => new Response("offline", { status: 503 });
  await assert.rejects(reviewProposal(proposal, "task", ollama), /HTTP 503/);
});

test("shadow hook never blocks and returns advisory feedback on the matching result", async () => {
  respond(revise);
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: () => {}, getSettings: () => ({}) } as never);
  const ctx = { hasUI: false, sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "simplify this" } }] } };
  const result = await hooks.get("tool_call")!({ toolName: "write", toolCallId: "one", input: longWrite }, ctx);
  assert.equal(result, undefined);
  assert.equal(await hooks.get("tool_result")!({ toolCallId: "other", content: [] }), undefined);
  const output = await hooks.get("tool_result")!({ toolCallId: "one", content: [{ type: "text", text: "written" }] });
  assert.match(output.content[1].text, /Local shadow review: revise/);
  assert.match(output.content[1].text, /Advisory only/);
});

test("a single-block edit receives advisory feedback without blocking", async () => {
  respond(revise);
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: () => {}, getSettings: () => ({}) } as never);
  const ctx = { hasUI: false, sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "simplify this" } }] } };
  const input = { path: "src/a.py", edits: edits.slice(0, 1) };
  assert.equal(await hooks.get("tool_call")!({ toolName: "edit", toolCallId: "short", input }, ctx), undefined);
  const output = await hooks.get("tool_result")!({ toolCallId: "short", content: [{ type: "text", text: "edited" }] });
  assert.match(output.content[1].text, /Advisory only/);
  assert.match(output.content[1].text, /simplicity/);
});

test("nested edits surface their advisories on the parent result", async () => {
  respond(revise);
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: () => {}, getSettings: () => ({}) } as never);
  const ctx = { hasUI: false, sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "simplify this" } }] } };
  for (const id of ["parent/1", "parent/2"]) {
    await hooks.get("tool_call")!({ toolName: "edit", toolCallId: id, parentToolCallId: "parent", input: { path: "src/a.py", edits: edits.slice(0, 1) } }, ctx);
    assert.equal(await hooks.get("tool_result")!({ toolCallId: id, parentToolCallId: "parent", content: [{ type: "text", text: "edited" }] }), undefined);
  }
  const structuredContent = { result: "done" };
  const output = await hooks.get("tool_result")!({ toolCallId: "parent", content: [{ type: "text", text: "done" }], structuredContent });
  assert.equal(output.content.length, 3);
  assert.match(output.content[1].text, /simplicity/);
  assert.match(output.content[2].text, /simplicity/);
  assert.deepEqual(output.structuredContent, structuredContent);
});

test("all command names toggle the same reviewer", async () => {
  const commands = new Map<string, { handler: Function }>();
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: (name: string, command: { handler: Function }) => commands.set(name, command), getSettings: () => ({}) } as never);
  const ctx = { hasUI: false, ui: { notify: () => {} }, sessionManager: { getBranch: () => [] } };
  await commands.get("shadow-review")!.handler("", ctx);
  assert.equal(await hooks.get("tool_call")!({ toolName: "write", toolCallId: "one", input: longWrite }, ctx), undefined);
  assert.equal(await hooks.get("tool_result")!({ toolCallId: "one", content: [] }), undefined);
  await commands.get("karpathy-inkling")!.handler("", ctx);
  respond(allow);
  await hooks.get("tool_call")!({ toolName: "write", toolCallId: "two", input: longWrite }, ctx);
  assert.ok(await hooks.get("tool_result")!({ toolCallId: "two", content: [] }));
  await commands.get("karpathy-review")!.handler("", ctx);
  assert.equal(await hooks.get("tool_call")!({ toolName: "write", toolCallId: "three", input: longWrite }, ctx), undefined);
  assert.equal(await hooks.get("tool_result")!({ toolCallId: "three", content: [] }), undefined);
});

test("shadow hook does not block when the reviewer fails", async () => {
  globalThis.fetch = async () => { throw new Error("offline"); };
  const hooks = new Map<string, Function>();
  extension({ on: (name: string, handler: Function) => hooks.set(name, handler), registerCommand: () => {}, getSettings: () => ({}) } as never);
  const ctx = { hasUI: false, sessionManager: { getBranch: () => [] } };
  assert.equal(await hooks.get("tool_call")!({ toolName: "write", toolCallId: "one", input: longWrite }, ctx), undefined);
  const output = await hooks.get("tool_result")!({ toolCallId: "one", content: [] });
  assert.match(output.content[0].text, /unavailable/);
});
