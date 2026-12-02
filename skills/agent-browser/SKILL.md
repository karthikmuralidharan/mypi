---
name: agent-browser
description: Default tool for browser automation and browser demo recordings in Pi. Use it to open, inspect, and interact with web pages, capture screenshots, or record browser actions. Use the existing signed-in Chrome instance only with the user's permission.
---

# agent-browser

Use Vercel's `agent-browser` CLI. Before operating the browser, load the official guide for the same CLI version:

```bash
npx --yes agent-browser@0.44.0 skills get core
```

Use `npx --yes agent-browser@0.44.0` in place of `agent-browser` in the guide's commands. This version supports recording an existing tab and avoids the older CLI on `PATH`. For recording options, run `npx --yes agent-browser@0.44.0 record --help`.

## Existing signed-in Chrome

- Use the existing instance when the user asks for it. Get permission before accessing the signed-in session. Do not switch to an isolated browser or ask the user to sign in again without discussing the change.
- Try `--auto-connect` first. If Chrome uses user-enabled remote debugging and automatic discovery fails, verify the local port belongs to Chrome. On the verified port, try `connect ws://127.0.0.1:<port>/devtools/browser`. If Chrome prompts, ask the user to select **Allow**.
- Use a named `--session`. List tabs, then select the requested tab. Do not inspect unrelated tabs, export cookies, or capture sign-in screens.

## Demo recordings

- Use `record start <local-path.mp4> --cursor` and `record stop` on the selected tab. Keep footage local unless the user asks to share it.
- If the user asks to feature a successful tool call, show its actual returned output as well as its input. Do not rerun a completed action just to record it unless the user wants a new run.
