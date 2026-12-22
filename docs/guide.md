# proofd guide

- [Choose a model](#choose-a-model)
- [Change the settings](#change-the-settings)
- [Change the prompt](#change-the-prompt)
- [Troubleshooting](#troubleshooting)
- [Build from source](#build-from-source)
- [Uninstall](#uninstall)

## Choose a model

proofd uses Claude Sonnet through the `claude` CLI. If only `opencode` is
installed, it uses that instead.

To choose another model, create `~/.config/proofd/config.toml`:

```toml
provider = "claude"
model = "opus"
```

### Use opencode

```toml
provider = "opencode"
model = "opencode/deepseek-v4.1-flash-free"
```

This is the default opencode model. It's free for a limited time, up to a usage
limit, and its provider
[keeps no data and doesn't train on it](https://opencode.ai/docs/zen/#privacy).
When you reach the limit, pick another model from `opencode models`.

opencode saves a session for each request, and proofd deletes it afterwards.

### Use a local model

Start the server in [LM Studio](https://lmstudio.ai), then use its address:

```toml
provider = "openai-compat"
base_url = "http://localhost:1234/v1"
model = "qwen/qwen3-4b-2507"
```

proofd sends no API key, so use a server on your Mac, not a hosted API.

Avoid models that reason, like Gemma 4: they can take longer than the 30 seconds
the Services menu allows.

## Change the settings

[`config.example.toml`](../config.example.toml) describes every setting, including
the timeout and the input limit. Put yours in `~/.config/proofd/config.toml`.

## Change the prompt

Copy [`prompts/proofread.md`](../prompts/proofread.md) to
`~/.config/proofd/proofread.md` and edit it.

The prompt can change what counts as an error, but not turn proofd into a
rewriter: it rejects a reply that translates the text, cuts much of it, or changes
its paragraphs.

## Troubleshooting

When something fails, the badge shows a short reason. The details are in
`~/Library/Logs/proofd-service.log`.

| Badge                | What to try                                                   |
| -------------------- | ------------------------------------------------------------- |
| Can't start provider | Set `provider_bin` in the config to the full path of the CLI. |
| Provider error       | Check the log for the cause, such as an expired login.        |
| Timed out            | Select less text, or use a faster model.                      |
| Unexpected reply     | Try again. The model's reply wasn't a revision of your text.  |

**macOS blocks the app.** It isn't notarized, so macOS blocks a copy downloaded in
a browser. Use the installer instead.

**Some text turned into Helvetica Neue.** When a selection mixes styles, that's
the name macOS gives the system font as it passes text between apps.

## Build from source

You need Xcode Command Line Tools and [Rust](https://rustup.rs) 1.88 or newer.

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

Like the installer, this puts `proofd.app` in `~/Applications` and links the
`proofd` command into `~/.local/bin`.

## Uninstall

```sh
pkill proofd-service-host
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
/System/Library/CoreServices/pbs -update
```

This keeps your config in `~/.config/proofd` and the logs in
`~/Library/Logs/proofd-service.log*`.
