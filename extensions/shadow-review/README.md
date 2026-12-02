# Local shadow reviewer

This Pi extension reviews source-code writes and edits with a local OpenAI-compatible server. It runs in shadow mode. It never blocks a tool call.

The reviewer checks each eligible `write` and `edit` before execution. It provides advisories on readability, simplicity, composability, testability, scope, and ambiguity. The advice appears in the tool result. For nested calls, the parent tool result carries the advice. Each eligible call waits for the local review. Shell writes and ordinary assistant messages are outside its scope.

## Use

1. Make sure that the configured local server is running.
2. Run `/reload` in Pi, or start a new session.
3. Use `/shadow-review` to disable or enable the reviewer for the current session. `/karpathy-review` and `/karpathy-inkling` remain aliases.

The extension sends the latest user message and a bounded proposal to the configured server. It excludes common secret paths and generated dependency directories. The proposal can still contain sensitive data. Review findings are added to the tool result and can be saved in the Pi session. No separate review log is written.

The model is set in `~/.pi/agent/settings.json`:

```json
{
  "shadowReview": {
    "baseUrl": "http://127.0.0.1:8000/v1",
    "model": "Inkling-2-Mini-oQ4e-mtp",
    "reasoningEffort": "low"
  }
}
```

Set `baseUrl` to the server's OpenAI-compatible base URL. Set `model` to an ID returned by that server's `/models` endpoint. Set `reasoningEffort` to `low`, `medium`, or `high` only when the server supports it. Omit it to use the server default. Then run `/reload` in Pi. Project settings can override the user setting. The old `karpathyReview` setting remains supported when `shadowReview` is absent. If omitted, the defaults are `http://127.0.0.1:11434/v1` and `inkling-2-mini:latest` for Ollama. The extension does not download models.

The server URL must use a loopback address. The extension refuses redirects. A local server can still route requests to a remote model. Select a local model to keep review inputs on this machine.

The extension asks for JSON and validates the response. Invalid, incomplete, or timed-out responses are reported as unavailable. The reviewer uses a 45-second timeout. It does not replace other safety checks.

## Tests

From the `mypi` repository root, run:

```bash
node --test extensions/shadow-review/reviewer.test.ts
```
