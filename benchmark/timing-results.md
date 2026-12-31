# Time per correction

|  | Runs | Median | Range |
| --- | --- | --- | --- |
| Qwen3 4B in llama.cpp, one sentence | 20 | 0.34 s | 0.28–0.55 s |
| Qwen3 4B in llama.cpp, 3,949 characters | 3 | 23.90 s | 23.44–23.93 s |
| OpenCode without a model, one sentence | 10 | 1.47 s | 1.45–1.68 s |
| Claude Sonnet through Claude Code, one sentence | 10 | 0.84 s | 0.78–0.93 s |
| GPT-6-Luna through Codex, one sentence | 10 | 2.88 s | 2.46–4.13 s |
| GLM-5.3 Flash through OpenCode, one sentence | 10 | 2.87 s | 2.34–3.14 s |

## Method

**What is timed.** The `proofd` command from start to exit, with the text on its input.
This includes starting the command-line tool, the network, the model, and proofd's checks of the reply.
It doesn't include the app reading the clipboard and showing the card.

**Texts.** The sentences are the first with an error in the [sentence benchmark](sentences.txt).
The long text is 17 of the 18 [longer texts](texts.txt), just under the 4,000-character limit.
Their order changes in each run, so the server can't reuse its work on the last one.

**Runs.** One at a time, after a warm-up run that isn't counted.
The warm-up leaves proofd's prompt in the local server's cache, as in normal use.
After each OpenCode run, the script waits until proofd has deleted the session.

**OpenCode without a model.** A local server stands in for the model and returns the text at once.
The result is the time that proofd and OpenCode add to a model's own.

**Settings.** The ones in the [guide](../docs/guide.md#change-the-model), including low reasoning for Codex and GLM-5.3 Flash.
Qwen3 4B was `unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M`, and `sonnet` was Claude Sonnet 5.6.

**System.** Apple M1 Pro with 32 GB of memory, macOS 15.8.5, load average 1.5 at the start.
Claude Code 2.1.358, Codex 0.171.0, OpenCode 2.4.5, and llama.cpp b13368-7b923e60a.

**Limitations.** These are results from one session on 2026-12-31.
Cloud models vary with the network, the provider's load, and the time of day.
With so few runs, the range doesn't show how slow a rare request can be.
The local model's time depends on the number of tokens, so other texts of the same length can take longer.
Other apps were open, which can slow it down.

## Reproduction

Sign in to `claude`, `codex`, and `opencode`, [start the local model](../docs/guide.md#set-up-a-local-model), and run:

```sh
cargo build --release && cd benchmark && npm install && node timing.mjs
```

This makes 11 requests to each of your three accounts.
